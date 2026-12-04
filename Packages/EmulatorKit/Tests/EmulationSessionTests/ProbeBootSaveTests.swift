import EmulationCore
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest
@testable import EmulationSession

private final class CoreBox: @unchecked Sendable { var core: FakeEmulatorCore? }

final class ProbeBootSaveTests: XCTestCase {
    private let signature: UInt32 = 0xFBAF_DB18

    private func save(signature: UInt32) -> Data {
        var data = Data(repeating: 0xFF, count: GBStudioSaveMigration.saveSize)
        for offset in 0..<4 { data[offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
        return data
    }

    private func rom(signature: UInt32) -> Data {
        var data = Data(repeating: 0xA5, count: 1024)
        for offset in 0..<4 { data[0x100 + offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
        return data
    }

    private struct Images: BuildImageResolving {
        let image: Data
        func resolveImageURL(buildID: UUID) throws -> URL { throw CocoaError(.fileNoSuchFile) }
        func readImage(buildID: UUID) throws -> Data { image }
    }

    private func probe(
        writes data: Data?, atFrame frame: UInt64 = 120, image: Data
    ) -> (ProbeBootSave, UUID) {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let build = Build(
            id: UUID(), gameID: UUID(), system: .gameBoyColor, displayName: "New", imageAssetID: UUID(),
            imageSHA256: String(repeating: "0", count: 64), sourceKind: .importedImage, isBase: false,
            createdAt: now, modifiedAt: now
        )
        let factory = FakeCoreFactory(
            descriptor: .init(identifier: "sameboy", version: "1.0.0"),
            batteryWrittenAtFrame: data.map { (frame, $0) }
        )
        let cores = ResolveCoreForBuild(builds: InMemoryBuildRepository([build]), registry: CoreRegistry(factories: [factory]))
        return (ProbeBootSave(images: Images(image: image), cores: cores), build.id)
    }

    func testAGameThatSavesAtBootHandsBackItsSave() throws {
        let boot = save(signature: signature)
        let (probe, buildID) = probe(writes: boot, image: rom(signature: signature))
        XCTAssertEqual(try probe.execute(buildID: buildID), boot)
    }

    func testAGameThatNeverSavesHandsBackNothingAfterTheFrameLimit() throws {
        let (probe, buildID) = probe(writes: nil, image: rom(signature: signature))
        XCTAssertNil(try probe.execute(buildID: buildID))
    }

    func testASaveSignedByAnotherBuildIsNotThisBuildsBootSave() throws {
        let (probe, buildID) = probe(writes: save(signature: 0x1CB3_5DF7), image: rom(signature: signature))
        XCTAssertNil(try probe.execute(buildID: buildID))
    }

    func testTheProbeDrainsAudioInBoundedChunks() throws {
        let boot = save(signature: signature)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let build = Build(
            id: UUID(), gameID: UUID(), system: .gameBoyColor, displayName: "New", imageAssetID: UUID(),
            imageSHA256: String(repeating: "0", count: 64), sourceKind: .importedImage, isBase: false,
            createdAt: now, modifiedAt: now
        )
        let factory = FakeCoreFactory(descriptor: .init(identifier: "sameboy", version: "1.0.0"), batteryWrittenAtFrame: (30, boot))
        let cores = ResolveCoreForBuild(builds: InMemoryBuildRepository([build]), registry: CoreRegistry(factories: [factory]))
        let created = CoreBox()
        let probe = ProbeBootSave(images: Images(image: rom(signature: signature)), cores: cores, onCore: { created.core = $0 as? FakeEmulatorCore })
        _ = try probe.execute(buildID: build.id)
        let largest = try XCTUnwrap(created.core).largestAudioDrainRequest
        XCTAssertGreaterThan(largest, 0, "audio is drained so the core's buffer doesn't fill")
        XCTAssertLessThanOrEqual(largest, 1 << 16, "SameBoyAdapter allocates an array of this size on every drain")
    }

    func testTheProbeStopsAsSoonAsTheSaveExists() throws {
        let boot = save(signature: signature)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let build = Build(
            id: UUID(), gameID: UUID(), system: .gameBoyColor, displayName: "New", imageAssetID: UUID(),
            imageSHA256: String(repeating: "0", count: 64), sourceKind: .importedImage, isBase: false,
            createdAt: now, modifiedAt: now
        )
        let factory = FakeCoreFactory(descriptor: .init(identifier: "sameboy", version: "1.0.0"), batteryWrittenAtFrame: (30, boot))
        let cores = ResolveCoreForBuild(builds: InMemoryBuildRepository([build]), registry: CoreRegistry(factories: [factory]))
        let created = CoreBox()
        let probe = ProbeBootSave(images: Images(image: rom(signature: signature)), cores: cores, onCore: { created.core = $0 as? FakeEmulatorCore })
        _ = try probe.execute(buildID: build.id)
        XCTAssertLessThanOrEqual(try XCTUnwrap(created.core).framesRun, 60, "checked every few frames, not run to the limit")
    }
}
