import EmulationCore
import EmulatorDomain
import Foundation

public enum RecordingCapturesError: Error, Equatable {
    /// The file holds no whole frame, so there is nothing to keep.
    case emptyRecording
}

/// Keeps recordings in their Game's Captures. A recording is written to its own file while it
/// runs and copied in once it stops. Nothing prunes recordings: only the player deletes them.
public struct RecordingCaptures: Sendable {
    private let captures: any CaptureRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let transactions: any LibraryTransactionRunner
    private let now: @Sendable () -> Date

    public init(
        captures: any CaptureRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        transactions: any LibraryTransactionRunner,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.captures = captures
        self.assets = assets
        self.assetStore = assetStore
        self.transactions = transactions
        self.now = now
    }

    /// Copies the recording at `sourceURL` into the Game's Captures as `id`, leaving the source
    /// for the caller to remove. Saving an `id` already kept returns that capture, so a retry adds
    /// nothing; one already in Recently Deleted returns nil, since nothing is brought back.
    /// `recordedAt` dates a recording made elsewhere, such as in Quick Play; it defaults to now.
    @discardableResult
    public func save(
        recordingAt sourceURL: URL, id: UUID, gameID: UUID, buildID: UUID?, saveProfileID: UUID?, recordedAt: Date? = nil
    ) throws -> Capture? {
        if let existing = try captures.fetchCapture(id: id) { return existing }
        let url = assetStore.captureURL(captureID: id, kind: .recording)
        let relativePath = try assetStore.managedRelativePath(for: url)
        // A capture's file is named for it, so its asset outliving the live row means the
        // recording is in Recently Deleted.
        guard try assets.fetchAsset(relativePath: relativePath) == nil else { return nil }
        let reader = try GameplayRecordingReader(data: Data(contentsOf: sourceURL, options: .mappedIfSafe))
        guard reader.frameCount > 0 else { throw RecordingCapturesError.emptyRecording }

        try assetStore.copyFileAtomically(from: sourceURL, to: url)
        let timestamp = now()
        let asset: ManagedAsset
        do {
            asset = ManagedAsset(
                id: UUID(), kind: .capture, storageClass: .userData,
                contentSHA256: try assetStore.hashFile(at: url), byteLength: try assetStore.fileByteLength(at: url),
                relativePath: relativePath, integrityStatus: .verified, createdAt: timestamp
            )
        } catch {
            try? assetStore.removeIfExists(url)
            throw error
        }
        let capture = Capture(
            id: id, gameID: gameID, buildID: buildID, saveProfileID: saveProfileID, kind: .recording,
            assetID: asset.id, createdAt: recordedAt ?? timestamp, modifiedAt: timestamp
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
        return capture
    }

    /// The recording's file, to read or export.
    public func recordingURL(for capture: Capture) throws -> URL {
        guard let asset = try assets.fetchAsset(id: capture.assetID) else { throw LibraryDeletionError.captureNotFound(capture.id) }
        return try assetStore.managedURL(relativePath: asset.relativePath)
    }
}
