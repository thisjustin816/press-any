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

    @Test("successive launches preserve old blanks, edits and clears while fresh imports use the full credit")
    func startupAndFreshImport() throws {
        let name = "Orbit [T-En by Jane v1.0 + notes].gb"
        let blank = try add(name)
        let cleared = try add("Orbit [v1.0].gb")
        let edited = try add("Orbit [v2.0].gb", version: "9")
        for build in [cleared, edited] {
            try builds.recordPlayerOverride(field: .versionString, value: build.versionString, ownerID: build.id, at: before)
        }
        let unchanged = [blank, cleared, edited]
        let evidence = try unchanged.map { try builds.fetchMetadataProvenance(ownerID: $0.id) }
        #expect(evidence[0].isEmpty)
        let legacy = try add("Orbit [v2] (v1).gb")
        #expect(try fill() == [legacy.id])
        for pass in 1...2 {
            if pass == 2 { #expect(try fill().isEmpty) }
            for (build, rows) in zip(unchanged, evidence) {
                #expect(try builds.fetchBuild(id: build.id) == build)
                #expect(try builds.fetchMetadataProvenance(ownerID: build.id) == rows)
            }
            #expect(try builds.fetchBuild(id: legacy.id)?.versionString == "1")
        }

        let harness = try ImportHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let url = harness.external.appendingPathComponent(name)
        try TestROM.make(title: "ORBIT").write(to: url)
        let analysis = try harness.analyzer.analyzeROM(at: url, targetGameID: nil)
        let result = try harness.committer.commit(ROMImportPlan(analysis: analysis,
            disposition: .createGame(title: "Orbit"), buildDisplayName: analysis.filenameMetadata.suggestedBuildName,
            markAsBase: false))
        #expect(result.build.versionString == "1.0")
        let rows = try harness.builds.fetchMetadataProvenance(ownerID: result.build.id)
        #expect(rows.first { $0.field == .versionString }?.source == .filename)
    }

    @Test("a new import keeps conflicting versions unresolved across launches")
    func unresolvedImport() throws {
        let harness = try ImportHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.root) }
        let url = harness.external.appendingPathComponent("Orbit [Hack by Jane v1.2] [Colors by Jean v1.3].gb")
        try TestROM.make(title: "ORBIT").write(to: url)
        let analysis = try harness.analyzer.analyzeROM(at: url, targetGameID: nil)
        let result = try harness.committer.commit(ROMImportPlan(analysis: analysis,
            disposition: .createGame(title: "Orbit"), buildDisplayName: analysis.filenameMetadata.suggestedBuildName,
            markAsBase: false))
        #expect(result.build.versionString == nil)
        let rows = try harness.builds.fetchMetadataProvenance(ownerID: result.build.id)
        #expect(rows.first { $0.field == .versionString }?.source == .filename)
        let fill = FillFilenameVersions(builds: harness.builds, assets: harness.assets, knownDumps: nil)
        for _ in 1...2 {
            #expect(try fill.execute().isEmpty)
            #expect(try harness.builds.fetchBuild(id: result.build.id) == result.build)
            #expect(try harness.builds.fetchMetadataProvenance(ownerID: result.build.id) == rows)
        }
    }

    @Test("a Version the player cleared stays empty")
    func keepsClearedVersion() throws {
        let build = try add("Moon.Garden.v1.4.0.gbc")
        try builds.recordPlayerOverride(field: .versionString, value: nil, ownerID: build.id, at: before)
        #expect(try fill().isEmpty)
        #expect(try builds.fetchBuild(id: build.id)?.versionString == nil)
    }
}
