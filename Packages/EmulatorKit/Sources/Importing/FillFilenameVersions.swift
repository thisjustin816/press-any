import EmulatorApplication
import EmulatorDomain
import Foundation
import GameIdentity

/// Fills an empty Version from the name a Build was imported under, for Builds imported before the
/// parser could read it. A Version the player cleared, or any Version with recorded provenance,
/// stays, and a Build that No-Intro lists keeps No-Intro's fields. The Build's name doesn't change.
public struct FillFilenameVersions: Sendable {
    private let builds: any BuildRepository
    private let assets: any ManagedAssetRepository
    private let knownDumps: KnownDumpIndex?
    private let transactions: any LibraryTransactionRunner
    private let now: @Sendable () -> Date

    public init(
        builds: any BuildRepository,
        assets: any ManagedAssetRepository,
        knownDumps: KnownDumpIndex?,
        transactions: any LibraryTransactionRunner = PassthroughTransactionRunner(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.builds = builds
        self.assets = assets
        self.knownDumps = knownDumps
        self.transactions = transactions
        self.now = now
    }

    /// Returns the IDs of the Builds it filled.
    @discardableResult
    public func execute() throws -> [UUID] {
        try builds.fetchImportedBuilds().filter { $0.versionString == nil }.compactMap { candidate in
            if let sha1 = candidate.imageSHA1, knownDumps?.dump(sha1: sha1) != nil { return nil }
            guard let filename = try assets.fetchAsset(id: candidate.imageAssetID)?.originalFilename else { return nil }
            let naming = FilenameMetadataParser.parse(filename: filename)
            guard let version = naming.buildMetadata.versionString else { return nil }
            return try transactions.run { [builds, now] () -> UUID? in
                // Read again, so an edit made since the list was fetched is kept.
                guard var build = try builds.fetchBuild(id: candidate.id), build.versionString == nil,
                      try !builds.fetchMetadataProvenance(ownerID: build.id).contains(where: { $0.field == .versionString })
                else { return nil }
                build.versionString = version
                build.versionSortKey = Build.versionSortKey(for: version)
                build.modifiedAt = now()
                try builds.updateBuildMetadata(build)
                try builds.saveMetadataProvenance(MetadataProvenance(field: .versionString, source: .filename,
                    confidence: MetadataConfidence(naming.confidence), providedValue: version,
                    recordedAt: build.modifiedAt), ownerID: build.id)
                return build.id
            }
        }
    }
}
