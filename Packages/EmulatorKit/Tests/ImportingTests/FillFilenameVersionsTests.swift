import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Importing
import Testing

@Suite("Filling versions from imported filenames")
struct FillFilenameVersionsTests {
    private let builds = InMemoryBuildRepository()
    private let assets = InMemoryAssetRepository()
    private let before = Date(timeIntervalSince1970: 10)
    private let now = Date(timeIntervalSince1970: 20)

    private func add(_ filename: String, version: String? = nil) throws -> Build {
        let asset = ManagedAsset(id: UUID(), kind: .sourceImage, storageClass: .source, contentSHA256: filename,
            byteLength: 32_768, relativePath: "Source/ROM/\(UUID().uuidString)", originalFilename: filename, createdAt: before)
        try assets.insertAsset(asset)
        let build = Build(id: UUID(), gameID: UUID(), system: .gameBoyColor, displayName: "My Name",
            imageAssetID: asset.id, imageSHA256: filename, sourceKind: .importedImage, versionString: version,
            createdAt: before, modifiedAt: before)
        try builds.insertBuild(build)
        return build
    }

    private func fill() throws -> [UUID] {
        try FillFilenameVersions(builds: builds, assets: assets, knownDumps: nil, now: { [now] in now }).execute()
    }

    @Test("an empty Version is filled once, with its sort key and source, and the name stays")
    func fillsEmptyVersion() throws {
        let build = try add("Moon.Garden.v1.4.0.gbc")
        #expect(try fill() == [build.id])
        let updated = try #require(try builds.fetchBuild(id: build.id))
        #expect(updated.versionString == "1.4.0")
        #expect(updated.versionSortKey == Build.versionSortKey(for: "1.4.0"))
        #expect(updated.displayName == "My Name")
        #expect(updated.modifiedAt == now)
        let row = try #require(try builds.fetchMetadataProvenance(ownerID: build.id).first { $0.field == .versionString })
        #expect(row.source == .filename)
        #expect(row.providedValue == "1.4.0")
        #expect(try fill().isEmpty)
    }

    @Test("a Version already set, or a filename without one, is left alone")
    func leavesOthers() throws {
        let set = try add("Moon.Garden.v1.4.0.gbc", version: "9")
        let none = try add("Moon Garden (USA).gbc")
        #expect(try fill().isEmpty)
        #expect(try builds.fetchBuild(id: set.id) == set)
        #expect(try builds.fetchBuild(id: none.id) == none)
    }

    @Test("a Version the player cleared stays empty")
    func keepsClearedVersion() throws {
        let build = try add("Moon.Garden.v1.4.0.gbc")
        try builds.recordPlayerOverride(field: .versionString, value: nil, ownerID: build.id, at: before)
        #expect(try fill().isEmpty)
        #expect(try builds.fetchBuild(id: build.id)?.versionString == nil)
    }
}
