import AssetStorage
import EmulationCore
import EmulatorApplication
import EmulatorKitTestSupport
import Foundation
import Importing
import MGBAAdapter
import QuickPlay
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
        XCTAssertFalse(session.canJoinLibrary)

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
            session: session, coreRegistry: CoreRegistry(factories: [MGBACoreFactory()]), assetStore: store
        )
    }
}
