import EmulationCore
import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import UniformTypeIdentifiers
import XCTest
@testable import PressAny

@MainActor
final class SharedFileTests: XCTestCase {
    func testReceiptKeepsBytesAndFilenameAfterSenderRemovesItsFile() throws {
        try withInbox { inbox, root, _ in
            for name in ["Example (Europe).GB", "staged.GB", "Example.gbc", "Update.ips", "Update.bps", "Update.ups", "Example.sav", "Example.SRM"] {
                let source = root.appendingPathComponent(name)
                let bytes = Data([1, 2, 3])
                try bytes.write(to: source)
                let received = try inbox.receive(source)
                XCTAssertEqual(received.originalFilename, name)
                XCTAssertEqual(received.url.lastPathComponent, name)
                XCTAssertNotEqual(received.url, source)
                try FileManager.default.removeItem(at: source)
                XCTAssertEqual(try Data(contentsOf: received.url), bytes)
                inbox.discard(received)
                XCTAssertFalse(FileManager.default.fileExists(atPath: received.url.path))
            }
        }
    }

    func testGameBoyAdvanceGamesAreAccepted() throws {
        try withInbox { inbox, root, _ in
            let game = root.appendingPathComponent("Buttons.GBA")
            try Data([1, 2, 3]).write(to: game)
            let zip = root.appendingPathComponent("Buttons.zip")
            try storedZip([("Buttons.gba", Data([1, 2, 3])), ("Buttons.sav", Data([4]))]).write(to: zip)

            XCTAssertEqual(try inbox.receive(game).kind, .rom)
            let extracted = try XCTUnwrap(inbox.receiveAll(zip).first)
            XCTAssertEqual(extracted.originalFilename, "Buttons.gba")
            XCTAssertNotNil(extracted.companionSaveURL)
            XCTAssertTrue(UTType.quickPlayFileTypes.contains(.gameBoyAdvanceROM))
        }
    }

    func testASharedRecordingOpensAndNamesItsGame() throws {
        try withInbox { inbox, root, _ in
            let details = SharedRecordingDetails(
                title: "Example", system: .gameBoy, imageSHA256: String(repeating: "a", count: 64), core: nil,
                recordedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
            let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), recentNanoseconds: 0)
            var recording = try recorder.start(includingRecent: false)
            for index in 0..<4 {
                recording.append(try recorder.append(RecordedFrame(
                    video: EmulatorVideoFrame(
                        width: 160, height: 144, bgra8888: Data(repeating: 0xFF, count: 160 * 144 * 4),
                        emulatedNanoseconds: 16_742_706
                    ),
                    input: .init(), samples: [], state: index == 0 ? Data("state".utf8) : nil
                )))
            }
            recording.append(try recorder.stop())
            let source = root.appendingPathComponent("game.recording")
            try recording.write(to: source)
            let shared = root.appendingPathComponent("Example.PAREC")
            try SharedRecording.write(details, recordingAt: source, to: shared)

            let received = try inbox.receive(shared)
            XCTAssertEqual(received.kind, .recording)
            let opened = try OpenedRecording.open(received)
            XCTAssertEqual(opened.details, details)
            XCTAssertEqual(opened.reader.frameCount, 4)
            XCTAssertNotNil(opened.thumbnail)
            XCTAssertEqual(try Data(contentsOf: opened.source.url), recording)
            XCTAssertEqual(opened.reader.resumePoint(at: 0)?.state, Data("state".utf8))
            inbox.discard(received)
            XCTAssertFalse(FileManager.default.fileExists(atPath: opened.source.url.path))

            // One inside a zip is left there: it's shared on its own.
            let zip = root.appendingPathComponent("Example.zip")
            try storedZip([("Example.parec", Data(contentsOf: shared)), ("game.gb", Data([1]))]).write(to: zip)
            XCTAssertEqual(try inbox.receiveAll(zip).map(\.kind), [.rom])
        }
    }

    func testAppOwnsTheTypeItsSharedRecordingsHave() throws {
        let declarations = try XCTUnwrap(Bundle.main.infoDictionary?["UTExportedTypeDeclarations"] as? [[String: Any]])
        let documents = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]])
        let identifier = UTType.sharedRecording.identifier
        let declaration = try XCTUnwrap(declarations.first { $0["UTTypeIdentifier"] as? String == identifier })
        let tags = try XCTUnwrap(declaration["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(tags["public.filename-extension"] as? [String], [SharedRecording.fileExtension])
        let document = try XCTUnwrap(documents.first { ($0["LSItemContentTypes"] as? [String])?.contains(identifier) == true })
        XCTAssertEqual(document["LSHandlerRank"] as? String, "Owner")
        XCTAssertEqual(UTType(filenameExtension: SharedRecording.fileExtension), .sharedRecording)
        XCTAssertTrue(UTType.importFileTypes.contains(.sharedRecording))
    }

    func testTheCopyIOSLeavesInDocumentsInboxIsRemovedWhetherOrNotItIsAccepted() throws {
        let documents = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
        let inboxFolder = documents.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inboxFolder, withIntermediateDirectories: true)
        try withInbox { inbox, _, _ in
            let accepted = inboxFolder.appendingPathComponent("Shared \(UUID().uuidString).gb")
            try Data([1, 2, 3]).write(to: accepted)
            let received = try inbox.receive(accepted)
            XCTAssertFalse(FileManager.default.fileExists(atPath: accepted.path))
            XCTAssertEqual(try Data(contentsOf: received.url), Data([1, 2, 3]))
            inbox.discard(received)

            let rejected = inboxFolder.appendingPathComponent("Shared \(UUID().uuidString).zip")
            try Data([1]).write(to: rejected)
            XCTAssertThrowsError(try inbox.receive(rejected))
            XCTAssertFalse(FileManager.default.fileExists(atPath: rejected.path))
        }
    }

    func testAZipYieldsItsROMsPatchesAndSavesAndSkipsEverythingElse() throws {
        try withInbox { inbox, root, _ in
            let source = root.appendingPathComponent("Mole Mania DX.zip")
            try storedZip([
                ("readme.txt", Data("read me".utf8)),
                ("Mole Mania DX/mole_mania_dx_v1_3.bps", Data([1, 2, 3])),
                ("game.gb", Data([4, 5])),
                ("game.srm", Data([6])),
            ]).write(to: source)
            let received = try inbox.receiveAll(source)
            XCTAssertEqual(received.map(\.originalFilename), ["mole_mania_dx_v1_3.bps", "game.gb", "game.srm"])
            XCTAssertEqual(received.map(\.kind), [.patch, .rom, .save])
            XCTAssertEqual(try Data(contentsOf: received[0].url), Data([1, 2, 3]))
            received.forEach(inbox.discard)

            let readmeOnly = root.appendingPathComponent("Readme.zip")
            try storedZip([("readme.txt", Data("read me".utf8))]).write(to: readmeOnly)
            XCTAssertThrowsError(try inbox.receiveAll(readmeOnly))
        }
    }

    func testDiscardKeepsSenderAndOtherQueuedCopies() throws {
        try withInbox { inbox, root, _ in
            let source = root.appendingPathComponent("Example.gb")
            try Data([1]).write(to: source)
            let first = try inbox.receive(source)
            let second = try inbox.receive(source)
            inbox.discard(first)
            inbox.discard(first)
            XCTAssertEqual(try Data(contentsOf: source), Data([1]))
            XCTAssertEqual(try Data(contentsOf: second.url), Data([1]))
            inbox.discard(second)
        }
    }

    func testRejectsRemoteURLsUnknownTypesFoldersAndLinks() throws {
        try withInbox { inbox, root, _ in
            XCTAssertThrowsError(try inbox.receive(URL(string: "https://example.com/game.gb")!))
            let text = root.appendingPathComponent("notes.txt")
            try Data([1]).write(to: text)
            XCTAssertThrowsError(try inbox.receive(text))
            let directory = root.appendingPathComponent("folder.gb")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            XCTAssertThrowsError(try inbox.receive(directory))
            let link = root.appendingPathComponent("link.gb")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: text)
            XCTAssertThrowsError(try inbox.receive(link))
        }
    }

    func testRejectsOversizedROMsPatchesAndSavesBeforeStaging() throws {
        try withInbox { inbox, root, _ in
            for (name, bytes) in [("large.gb", 8 * 1024 * 1024 + 1), ("large.bps", 64 * 1024 * 1024 + 1), ("large.srm", 4 * 1024 * 1024 + 1)] {
                let source = root.appendingPathComponent(name)
                try Data(repeating: 0, count: bytes).write(to: source)
                XCTAssertThrowsError(try inbox.receive(source)) { error in
                    XCTAssertTrue(error is ImportSizeError)
                }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Library/Staging").path))
        }
    }

    func testSharedROMReviewAndQuickPlayKeepFilenameAndSurviveReceiptCleanup() throws {
        try withInbox { inbox, root, container in
            let source = root.appendingPathComponent("Example (Europe) (Rev A).gb")
            let bytes = Data(repeating: 0, count: 0x8000)
            try bytes.write(to: source)
            let received = try inbox.receive(source)
            let coordinator = ImportCoordinator(
                analyzer: container.importAnalyzer,
                committer: container.importCommitter,
                assetStore: container.fileStore
            )
            let analysis = try coordinator.analyzeROM(at: received.url)
            let review = ImportReviewViewModel(analysis: analysis, games: [], coordinator: coordinator)
            let session = try container.quickPlayWorkspace.start(romURL: received.url)
            let result = try review.commit()
            inbox.discard(received)
            XCTAssertEqual(result.build.region, "Europe")
            XCTAssertEqual(result.build.revision, "A")
            XCTAssertEqual(result.sourceAsset.originalFilename, source.lastPathComponent)
            XCTAssertEqual(session.originalFilename, source.lastPathComponent)
            XCTAssertEqual(try Data(contentsOf: session.imageURL), bytes)
            XCTAssertEqual(try Data(contentsOf: container.launchImageResolver.resolve(buildID: result.build.id)), bytes)
            XCTAssertEqual(try Data(contentsOf: source), bytes)
        }
    }

    func testSharedPatchCreatesASeparateBuildAndPreservesBothSources() throws {
        try withInbox { inbox, root, container in
            let rom = root.appendingPathComponent("Example.gb")
            let original = Data(repeating: 0, count: 0x8000)
            try original.write(to: rom)
            let analysis = try container.importAnalyzer.analyzeROM(at: rom, targetGameID: nil)
            let imported = try container.importCommitter.commit(.init(
                analysis: analysis,
                disposition: .createGame(title: "Example"),
                buildDisplayName: "Original",
                markAsBase: true
            ))
            let patch = root.appendingPathComponent("Update.ips")
            // One IPS record changes byte 1; the generated cartridge header remains valid for import.
            let patchBytes = Data("PATCH".utf8) + Data([0, 0, 1, 0, 1, 0x58]) + Data("EOF".utf8)
            try patchBytes.write(to: patch)
            let received = try inbox.receive(patch)
            let build = try container.patchCreator.execute(.init(
                gameID: imported.game.id,
                baseBuildID: imported.build.id,
                patchURLs: [received.url],
                displayName: "Update"
            ))
            inbox.discard(received)
            XCTAssertNotEqual(build.id, imported.build.id)
            XCTAssertEqual(build.parentBuildID, imported.build.id)
            var expected = original
            expected[1] = 0x58
            XCTAssertEqual(try Data(contentsOf: container.launchImageResolver.resolve(buildID: build.id)), expected)
            XCTAssertEqual(try Data(contentsOf: container.launchImageResolver.resolve(buildID: imported.build.id)), original)
            XCTAssertEqual(try Data(contentsOf: patch), patchBytes)
            let recipe = try XCTUnwrap(container.repositories.patchRecipes.fetchPatchRecipe(resultBuildID: build.id))
            let asset = try XCTUnwrap(container.repositories.assets.fetchAsset(id: recipe.items[0].patchAssetID))
            XCTAssertEqual(asset.originalFilename, patch.lastPathComponent)
        }
    }

    func testImportFileAcceptsEveryKindTheShareSheetDoes() {
        for fileExtension in ["gb", "gbc", "gba", "ips", "bps", "ups", "sav", "srm", "zip"] {
            let type = UTType(filenameExtension: fileExtension)
            XCTAssertTrue(UTType.importFileTypes.contains { type?.conforms(to: $0) == true }, fileExtension)
        }
    }

    func testAppRegistersTheFileTypesUsedByItsPickers() throws {
        let declarations = try XCTUnwrap(Bundle.main.infoDictionary?["UTImportedTypeDeclarations"] as? [[String: Any]])
        let documents = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]])
        let expected: [(identifier: String, suffixes: [String], compatible: [String])] = [
            ("com.thisjustin816.emulator.rom.gb", ["gb"], [
                "com.rileytestut.delta.game.gbc", "com.provenance.rom.gb",
                "com.github.liji32.sameboy.gb", "com.retroarch.gb",
                "public.aoshuang.game.gb", "public.aoshuang.game.gbc"
            ]),
            ("com.thisjustin816.emulator.rom.gbc", ["gbc"], [
                "com.rileytestut.delta.game.gbc", "com.provenance.rom.gbc",
                "com.github.liji32.sameboy.gbc", "com.retroarch.gbc",
                "public.aoshuang.game.gbc"
            ]),
            ("com.thisjustin816.emulator.rom.gba", ["gba"], ["com.rileytestut.delta.game.gba"]),
            ("com.thisjustin816.emulator.patch.ips", ["ips"], []),
            ("com.thisjustin816.emulator.patch.bps", ["bps"], []),
            ("com.thisjustin816.emulator.patch.ups", ["ups"], []),
            ("com.thisjustin816.emulator.save", ["sav", "srm"], [])
        ]
        for (identifier, suffixes, compatible) in expected {
            let label = "\(suffixes.joined(separator: ", ")): \(identifier)"
            let matchingDocuments = documents.filter {
                ($0["LSItemContentTypes"] as? [String] ?? []).contains(identifier)
            }
            XCTAssertEqual(matchingDocuments.count, 1, label)
            let document = try XCTUnwrap(matchingDocuments.first, label)
            XCTAssertEqual(document["LSHandlerRank"] as? String, "Owner", label)
            XCTAssertEqual(document["CFBundleTypeRole"] as? String, "Viewer", label)
            let registered = Set(try XCTUnwrap(document["LSItemContentTypes"] as? [String]))
            XCTAssertTrue(Set(compatible).isSubset(of: registered), label)
            let declaration = try XCTUnwrap(declarations.first { $0["UTTypeIdentifier"] as? String == identifier }, label)
            let tags = try XCTUnwrap(declaration["UTTypeTagSpecification"] as? [String: Any])
            XCTAssertEqual(tags["public.filename-extension"] as? [String], suffixes, label)
            XCTAssertTrue(UTType(importedAs: identifier).conforms(to: .data), label)
            // Files gives a file the type the system resolves for its extension, which can be the
            // system's own, as iOS 27.2 does for .ips crash reports. The app is offered for that type
            // too, at Alternate so files of that type keep opening where they did.
            for suffix in suffixes {
                let resolved = try XCTUnwrap(UTType(filenameExtension: suffix), suffix).identifier
                let listing = documents.filter { ($0["LSItemContentTypes"] as? [String] ?? []).contains(resolved) }
                XCTAssertFalse(listing.isEmpty, "\(suffix) resolves to \(resolved), which the app doesn't list")
                if resolved != identifier {
                    for other in listing {
                        XCTAssertEqual(other["LSHandlerRank"] as? String, "Alternate", "\(suffix) resolves to \(resolved)")
                        XCTAssertEqual(other["CFBundleTypeRole"] as? String, "Viewer", "\(suffix) resolves to \(resolved)")
                    }
                }
            }
        }
        // Manic EMU types every .sav and .srm as one type shared with other systems' saves; Files gives a
        // file that one type, so Press Any is offered for it only when it lists the type.
        let manicSave = try XCTUnwrap(documents.first { ($0["LSItemContentTypes"] as? [String])?.contains("public.aoshuang.gamesave") == true },
                                      "Manic EMU's save type")
        XCTAssertEqual(manicSave["LSHandlerRank"] as? String, "Alternate", "taps on other systems' saves stay with Manic EMU")
        XCTAssertEqual(manicSave["CFBundleTypeRole"] as? String, "Viewer")
        let zip = try XCTUnwrap(documents.first { ($0["LSItemContentTypes"] as? [String])?.contains("com.pkware.zip-archive") == true },
                                "Files types a .zip as com.pkware.zip-archive")
        XCTAssertEqual(zip["LSHandlerRank"] as? String, "Alternate", "other zips keep opening where they did")
        XCTAssertTrue((zip["LSItemContentTypes"] as? [String] ?? []).contains("public.aoshuang.zip"), "Manic EMU's zip type")
        let exported = Bundle.main.infoDictionary?["UTExportedTypeDeclarations"] as? [[String: Any]] ?? []
        for declaration in exported {
            let tags = declaration["UTTypeTagSpecification"] as? [String: Any] ?? [:]
            let suffixes = tags["public.filename-extension"] as? [String]
                ?? (tags["public.filename-extension"] as? String).map { [$0] } ?? []
            XCTAssertTrue(Set(suffixes.map { $0.lowercased() }).isDisjoint(with: expected.flatMap { $0.suffixes }))
        }
    }

    func testPickedROMsOpenAsOneListWithTheirSavesAndTheRestFollows() throws {
        try withInbox { inbox, root, _ in
            let files = ["Moon Garden.gb", "Moon Garden.sav", "Pixel Pond.gbc", "Other.sav", "Update.ips", "Readme.txt"]
            let urls = try files.enumerated().map { index, name in
                let url = root.appendingPathComponent(name)
                try Data([UInt8(index)]).write(to: url)
                return url
            }
            let arrivals = inbox.receiveImports(urls)
            guard case .file(let list) = arrivals.first else { return XCTFail("the list opens first") }
            XCTAssertEqual(list.kind, .list)
            XCTAssertEqual(list.members.map(\.originalFilename), ["Moon Garden.gb", "Pixel Pond.gbc", "Moon Garden.sav"])
            XCTAssertEqual(list.refused.map(\.filename), ["Readme.txt"])
            XCTAssertEqual(list.followingCount, 2)
            XCTAssertEqual(arrivals.dropFirst().map(filename), ["Other.sav", "Update.ips"])
            inbox.discard(list)
            for member in list.members { XCTAssertFalse(FileManager.default.fileExists(atPath: member.url.path)) }

            let single = inbox.receiveImports(Array(urls.prefix(2)))
            XCTAssertEqual(single.map(filename), ["Moon Garden.gb", "Moon Garden.sav"], "one ROM opens Import Review by itself")
        }
    }

    func testAnImportListAddsBuildsToOneGameAndSkipsACopy() async throws {
        try await withList([
            ("Moon Garden v1.0.gb", 1), ("Moon Garden v1.1.gb", 2), ("Pixel Pond.gb", 3), ("Copy.gb", 3), ("Pixel Pond.sav", 9),
        ]) { list, container in
            await list.read()
            XCTAssertEqual(list.rows.map(\.role), [
                .onItsOwn, .build(of: list.rows[0].id), .onItsOwn, .sameFile(as: list.rows[2].id),
            ])
            XCTAssertEqual(list.importCount, 3)
            XCTAssertTrue(list.hasSave(list.rows[2]))
            let finished = await list.importChosen()
            XCTAssertTrue(finished, list.rows.compactMap { $0.failure ?? $0.warning }.joined())

            let games = try container.repositories.games.fetchGames()
            XCTAssertEqual(Set(games.map(\.primaryTitle)), ["Moon Garden", "Pixel Pond"])
            let garden = try XCTUnwrap(games.first { $0.primaryTitle == "Moon Garden" })
            let builds = container.builds(in: garden.id)
            XCTAssertEqual(Set(builds.map(\.versionString)), ["1.0", "1.1"])
            let pond = try XCTUnwrap(games.first { $0.primaryTitle == "Pixel Pond" })
            XCTAssertEqual(container.builds(in: pond.id).count, 1)
            XCTAssertEqual(try container.repositories.saveProfiles.fetchSaveProfiles(gameID: pond.id).map(\.displayName), ["Pixel Pond"])
        }
    }

    func testAnImportListLeavesOutWhatIsUntickedAndKeepsGamesApartWhenAsked() async throws {
        try await withList([("Moon Garden v1.0.gb", 1), ("Moon Garden v1.1.gb", 2), ("Pixel Pond.gb", 3)]) { list, container in
            await list.read()
            list.setIncluded(false, list.rows[2].id)
            list.setSeparate(true, list.rows[1].id)
            XCTAssertEqual(list.rows[1].role, .onItsOwn)
            XCTAssertTrue(list.leavesSomethingOut)
            XCTAssertEqual(list.importCount, 2)
            _ = await list.importChosen()
            XCTAssertEqual(try container.repositories.games.fetchGames().map(\.primaryTitle), ["Moon Garden", "Moon Garden"])
        }
    }

    func testAnImportListGoesOnPastAFileItCannotRead() async throws {
        try await withList([("Broken.gb", nil), ("Pixel Pond.gb", 3)]) { list, container in
            await list.read()
            XCTAssertNotNil(list.rows[0].failure)
            let finished = await list.importChosen()
            XCTAssertFalse(finished, "the list stays to name the file")
            XCTAssertEqual(list.phase, .finished)
            XCTAssertEqual(list.importedCount, 1)
            XCTAssertEqual(try container.repositories.games.fetchGames().map(\.primaryTitle), ["Pixel Pond"])
        }
    }

    func testAnImportListNeverReplacesAGamesPreferredSave() async throws {
        try await withList([("Moon Garden v1.0.gb", 1), ("Pixel Pond.gb", 3), ("Pixel Pond.sav", 9)]) { list, container in
            await list.read()
            _ = await list.importChosen()
            let pond = try XCTUnwrap(try container.repositories.games.fetchGames().first { $0.primaryTitle == "Pixel Pond" })
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let urls = try [("Pixel Pond v2.gb", rom(4)), ("Pixel Pond v3.gb", rom(5)), ("Pixel Pond v2.sav", Data(repeating: 8, count: 0x2000))].map {
                let url = folder.appendingPathComponent($0.0)
                try $0.1.write(to: url)
                return url
            }
            guard case .file(let file) = container.sharedFileInbox.receiveImports(urls).first else { return XCTFail("no list") }
            let second = ImportListModel(list: file, container: container)
            await second.read()
            second.rows[0].review?.destination = .existing(pond.id)
            _ = await second.importChosen()
            let saves = try container.repositories.saveProfiles.fetchSaveProfiles(gameID: pond.id)
            let preferred = try container.repositories.games.fetchGame(id: pond.id)?.preferredSaveProfileID
            XCTAssertEqual(saves.count, 2)
            XCTAssertEqual(saves.first { $0.id == preferred }?.displayName, "Pixel Pond")
        }
    }

    private func filename(_ arrival: SharedArrival) -> String? {
        if case .file(let file) = arrival { file.originalFilename } else { nil }
    }

    private func rom(_ mark: UInt8) -> Data { Data(repeating: 0, count: 0x7fff) + [mark] }

    /// Opens the import list on files picked together; a ROM without a mark is empty.
    private func withList(
        _ files: [(name: String, mark: UInt8?)],
        _ body: @MainActor (ImportListModel, AppContainer) async throws -> Void
    ) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root.appendingPathComponent("Library"))
        let urls = try files.map { file in
            let url = root.appendingPathComponent(file.name)
            let bytes = file.mark.map { file.name.hasSuffix("sav") ? Data(repeating: $0, count: 0x2000) : rom($0) }
            try (bytes ?? Data()).write(to: url)
            return url
        }
        guard case .file(let list) = container.sharedFileInbox.receiveImports(urls).first else { return XCTFail("no list") }
        try await body(ImportListModel(list: list, container: container), container)
    }

    /// A zip whose entries are stored uncompressed, which is enough to test the inbox; the reader's
    /// own tests cover deflate.
    private func storedZip(_ files: [(String, Data)]) -> Data {
        func le16(_ value: Int) -> Data { Data([UInt8(value & 0xff), UInt8(value >> 8 & 0xff)]) }
        func le32(_ value: UInt32) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        func crc32(_ data: Data) -> UInt32 {
            var crc: UInt32 = 0xffff_ffff
            for byte in data {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
            }
            return ~crc
        }
        var archive = Data()
        var directory = Data()
        for (name, data) in files {
            let nameData = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(archive.count)
            archive += le32(0x0403_4b50) + le16(20) + le16(0) + le16(0) + le16(0) + le16(0)
            archive += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(nameData.count) + le16(0)
            archive += nameData + data
            directory += le32(0x0201_4b50) + le16(20) + le16(20) + le16(0) + le16(0) + le16(0) + le16(0)
            directory += le32(crc) + le32(UInt32(data.count)) + le32(UInt32(data.count)) + le16(nameData.count)
            directory += le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + nameData
        }
        let directoryOffset = UInt32(archive.count)
        archive += directory
        archive += le32(0x0605_4b50) + le16(0) + le16(0) + le16(files.count) + le16(files.count)
        archive += le32(UInt32(directory.count)) + le32(directoryOffset) + le16(0)
        return archive
    }

    private func withInbox(_ body: (SharedFileInbox, URL, AppContainer) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root.appendingPathComponent("Library"))
        try body(container.sharedFileInbox, root, container)
    }
}
