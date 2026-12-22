import AssetStorage
import EmulationCore
import EmulatorApplication
import EmulatorKitTestSupport
import Foundation
import Importing
import MGBAAdapter
import QuickPlay
import SameBoyAdapter
import XCTest

/// Quick Play running `gba-buttons.gba` on mGBA, from the file to a resumed session.
final class GameBoyAdvanceQuickPlayTests: XCTestCase {
    private var root: URL!
    private var store: ManagedFileStore!
    private var workspace: QuickPlayWorkspace!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmulatorKit-GBAQuickPlay-\(UUID().uuidString)", isDirectory: true)
        store = try ManagedFileStore(rootURL: root.appendingPathComponent("Managed", isDirectory: true))
        workspace = QuickPlayWorkspace(
            profiles: InMemorySaveProfileRepository(), assets: InMemoryAssetRepository(), assetStore: store
        )
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testAKeptSessionResumesItsSaveAndWhereItLeftOff() throws {
        let session = try workspace.start(romURL: write(TestROMFixtures.rom("gba-buttons.gba"), named: "Buttons.GBA"))
        XCTAssertEqual(session.system, .gameBoyAdvance)

        let first = makeRuntime(session)
        try first.start()
        for _ in 0..<30 { _ = try first.stepFrame() }
        _ = try first.stepFrame(input: .init(a: true))
        let left = try first.stepFrame(input: .init(l: true, r: true))
        XCTAssertEqual(left.width, 240)
        XCTAssertEqual(left.height, 160)
        try first.stop(createAutoState: true)

        let save = try XCTUnwrap(workspace.temporaryBatteryData(sessionID: session.id))
        XCTAssertEqual(Array(save.prefix(4)), [UInt8(ascii: "P"), UInt8(ascii: "A"), 2, 0])

        // The saved counter would read 3 had the game started over.
        let second = makeRuntime(try workspace.load(sessionID: session.id))
        try second.start()
        XCTAssertFalse(second.autoStateRejected)
        for _ in 0..<30 { _ = try second.stepFrame() }
        try second.flushBattery()
        XCTAssertEqual(try workspace.temporaryBatteryData(sessionID: session.id), save)
    }

    /// One library records a game with a save, and another plays on from the middle of the file with
    /// nothing but its own copy of the ROM. Pressing the recorded buttons shows the recorded frames.
    func testASharedRecordingPlaysOnFromTheMiddleOnEachCore() throws {
        for (name, frames) in [("gba-buttons.gba", 90), ("mbc5-battery.gb", 90), ("gbstudio-gbc.gbc", 240)] {
            let rom = try write(TestROMFixtures.rom(name), named: name)
            let sender = try workspace.start(romURL: rom)
            let sending = makeRuntime(sender)
            try sending.start()
            let recorder = GameplayRecorder(
                header: GameplayRecordingHeader(sampleRate: 48_000),
                buttons: sender.system == .gameBoyAdvance ? .gameBoyAdvance : .gameBoy, recentNanoseconds: 0
            )
            var file = try recorder.start(includingRecent: false)
            for index in 0..<frames {
                let state = index % 30 == 0 ? try sending.serializedState() : nil
                let input = EmulatorInputState(right: index % 20 > 10, a: index % 7 == 3, start: index == 40)
                let video = try sending.stepFrame(input: input)
                file.append(try recorder.append(RecordedFrame(video: video, input: input, samples: [], state: state)))
            }
            file.append(try recorder.stop())
            try sending.stop(createAutoState: false)

            let source = root.appendingPathComponent("\(name).recording"), shared = root.appendingPathComponent("\(name).parec")
            try file.write(to: source)
            let details = SharedRecordingDetails(
                title: name, system: sender.system, imageSHA256: sender.imageSHA256, core: nil, recordedAt: Date()
            )
            try SharedRecording.write(details, recordingAt: source, to: shared)

            let opened = try SharedRecording(data: Data(contentsOf: shared, options: .mappedIfSafe))
            let reader = try GameplayRecordingReader(data: opened.recording)
            let point = try XCTUnwrap(reader.resumePoint(at: reader.durationNanoseconds / 2), name)
            XCTAssertGreaterThan(point.nanoseconds, 0, name)
            let receiver = try workspace.start(romURL: rom, initialState: point.state)
            XCTAssertEqual(receiver.imageSHA256, opened.details.imageSHA256)
            let playing = makeRuntime(receiver)
            try playing.start()
            XCTAssertFalse(playing.autoStateRejected, name)

            var elapsed: UInt64 = 0, compared = 0
            try reader.forEachFrame { recorded in
                defer { elapsed += recorded.video.emulatedNanoseconds }
                guard elapsed >= point.nanoseconds else { return }
                let video = try playing.stepFrame(input: recorded.input)
                XCTAssertTrue(video.bgra8888 == recorded.video.bgra8888, "\(name) at \(elapsed) ns")
                compared += 1
            }
            XCTAssertGreaterThanOrEqual(compared, frames / 2, name)
            // The save the game had made by then comes with the state and is kept as the session's own.
            let save = try workspaceSave(of: playing, receiver)
            if name != "gbstudio-gbc.gbc" { XCTAssertNotNil(save, name) }
        }
    }

    private func workspaceSave(of runtime: QuickPlayRuntimeSession, _ session: QuickPlaySession) throws -> Data? {
        try runtime.stop(createAutoState: true)
        return try workspace.temporaryBatteryData(sessionID: session.id)
    }

    func testAFileThatIsNotAGameLeavesNoSession() throws {
        for data in [Data(), Data(count: 1_024), TestROM.make(title: "GB")] {
            XCTAssertThrowsError(try workspace.start(romURL: write(data, named: "Not a game.gba"))) {
                XCTAssertEqual($0 as? GBAROMHeaderError, .notAGame)
            }
        }
        XCTAssertEqual(try workspace.sessions(), [])
    }

    func testAGameBoyAdvanceGameMayBeLargerThanAGameBoyOne() throws {
        var image = try TestROMFixtures.rom("gba-buttons.gba")
        image.append(Data(count: Int(ImportSizeLimit.rom.bytes)))
        XCTAssertNoThrow(try workspace.start(romURL: write(image, named: "Large.gba")))
        XCTAssertThrowsError(try workspace.start(romURL: write(image, named: "Large.gb"))) {
            XCTAssertEqual($0 as? ImportSizeError, .fileTooLarge(limit: ImportSizeLimit.rom.bytes))
        }
        image.append(Data(count: Int(ImportSizeLimit.gameBoyAdvanceROM.bytes)))
        XCTAssertThrowsError(try workspace.start(romURL: write(image, named: "Too large.gba"))) {
            XCTAssertEqual($0 as? ImportSizeError, .fileTooLarge(limit: ImportSizeLimit.gameBoyAdvanceROM.bytes))
        }
    }

    private func write(_ data: Data, named name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func makeRuntime(_ session: QuickPlaySession) -> QuickPlayRuntimeSession {
        QuickPlayRuntimeSession(
            session: session, coreRegistry: CoreRegistry(factories: [MGBACoreFactory(), SameBoyCoreFactory()]), assetStore: store
        )
    }
}
