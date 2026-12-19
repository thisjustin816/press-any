import EmulatorDomain
import Foundation

public enum ScreenshotCapturesError: Error, Equatable {
    /// The data isn't a PNG image.
    case notAPNG
}

/// Keeps screenshots in their Game's Captures, as PNGs of the frame at its native size. They count
/// toward the same number of kept captures as prints, so each new one may push the Game's oldest
/// unpinned prints and screenshots into Recently Deleted.
public struct ScreenshotCaptures: Sendable {
    private let captures: any CaptureRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let transactions: any LibraryTransactionRunner
    private let deletion: LibraryDeletionOperations
    private let keptCaptures: @Sendable () -> Int?
    private let now: @Sendable () -> Date

    /// `keptCaptures` is how many unpinned prints and screenshots a Game keeps, or nil to keep
    /// them all, as `PrintCaptures.keptPrints()` gives it.
    public init(
        captures: any CaptureRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        transactions: any LibraryTransactionRunner,
        deletion: LibraryDeletionOperations,
        keptCaptures: @escaping @Sendable () -> Int?,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.captures = captures
        self.assets = assets
        self.assetStore = assetStore
        self.transactions = transactions
        self.deletion = deletion
        self.keptCaptures = keptCaptures
        self.now = now
    }

    /// Keeps `png` in the Game's Captures as `id`. Saving an `id` already kept returns that
    /// capture, so a retry adds nothing; one already in Recently Deleted returns nil, since
    /// nothing is brought back. `takenAt` dates a screenshot taken elsewhere, such as in Quick
    /// Play; it defaults to now.
    @discardableResult
    public func save(
        png: Data, id: UUID, gameID: UUID, buildID: UUID?, saveProfileID: UUID?, takenAt: Date? = nil
    ) throws -> Capture? {
        guard png.starts(with: Self.pngSignature) else { throw ScreenshotCapturesError.notAPNG }
        if let existing = try captures.fetchCapture(id: id) { return existing }
        let url = assetStore.captureURL(captureID: id, kind: .screenshot)
        let relativePath = try assetStore.managedRelativePath(for: url)
        // A capture's file is named for it, so its asset outliving the live row means the
        // screenshot is in Recently Deleted.
        guard try assets.fetchAsset(relativePath: relativePath) == nil else { return nil }
        try assetStore.writeDataAtomically(png, to: url)
        let timestamp = now()
        let asset = ManagedAsset(
            id: UUID(), kind: .capture, storageClass: .userData,
            contentSHA256: assetStore.hashData(png), byteLength: Int64(png.count),
            relativePath: relativePath, integrityStatus: .verified, createdAt: timestamp
        )
        let capture = Capture(
            id: id, gameID: gameID, buildID: buildID, saveProfileID: saveProfileID, kind: .screenshot,
            assetID: asset.id, createdAt: takenAt ?? timestamp, modifiedAt: timestamp
        )
        do {
            try transactions.run { [assets, captures] in
                try assets.insertAsset(asset)
                try captures.insertCapture(capture)
            }
        } catch {
            try? assetStore.removeIfExists(url)
            throw error
        }
        if let keepCount = keptCaptures() {
            try deletion.cleanCaptures(gameID: gameID, keepCount: keepCount)
        }
        return capture
    }

    /// The screenshot's PNG file, to show or share.
    public func imageURL(for capture: Capture) throws -> URL {
        guard let asset = try assets.fetchAsset(id: capture.assetID) else { throw LibraryDeletionError.captureNotFound(capture.id) }
        return try assetStore.managedURL(relativePath: asset.relativePath)
    }

    static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
}
