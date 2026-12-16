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

    /// Where a library recording is written while it runs, with a note of the Game, Build and Save
    /// Profile it belongs to. A recording left there because the app ended, or its copy into
    /// Captures failed, is kept by `recoverUnfinished()` at the next launch, unless the session it
    /// belongs to reopens and carries it on (`leftOpen(reopening:startedBefore:)`).
    public func beginRecording(id: UUID, gameID: UUID, buildID: UUID?, saveProfileID: UUID?, startedAt: Date) throws -> URL {
        let note = UnfinishedRecording(id: id, gameID: gameID, buildID: buildID, saveProfileID: saveProfileID, startedAt: startedAt)
        try FileManager.default.createDirectory(at: unfinishedFolder, withIntermediateDirectories: true)
        try assetStore.writeDataAtomically(try JSONEncoder().encode(note), to: noteURL(id))
        return unfinishedURL(id)
    }

    /// Keeps a recording `beginRecording` started in its Game's Captures, then removes its file and
    /// note. One with no whole frame is removed and throws `emptyRecording`; any other failure leaves
    /// both for the next launch.
    @discardableResult
    public func finishRecording(id: UUID) throws -> Capture? {
        var note = try JSONDecoder().decode(UnfinishedRecording.self, from: assetStore.readData(at: noteURL(id)))
        if note.stopped != true {
            // A recording whose copy fails stays behind for the next launch, which must keep it
            // rather than carry it on.
            note.stopped = true
            try? assetStore.writeDataAtomically(try JSONEncoder().encode(note), to: noteURL(id))
        }
        do {
            let capture = try save(
                recordingAt: unfinishedURL(id), id: id, gameID: note.gameID, buildID: note.buildID,
                saveProfileID: note.saveProfileID, recordedAt: note.startedAt
            )
            removeUnfinished(id)
            return capture
        } catch RecordingCapturesError.emptyRecording {
            removeUnfinished(id)
            throw RecordingCapturesError.emptyRecording
        } catch GameplayRecordingError.notARecording {
            // Cut off before its header was written.
            removeUnfinished(id)
            throw RecordingCapturesError.emptyRecording
        }
    }

    /// Keeps every recording a previous run left unfinished: those started before `launchedAt`, so
    /// one this run is still writing is left alone, other than `except`, which a reopened session
    /// may carry on. Returns how many were kept.
    @discardableResult
    public func recoverUnfinished(startedBefore launchedAt: Date, except: UUID? = nil) -> Int {
        var kept = 0
        for note in unfinishedNotes() where note.startedAt < launchedAt && note.id != except {
            if !assetStore.fileExists(at: unfinishedURL(note.id)) {
                removeUnfinished(note.id)
                continue
            }
            if (try? finishRecording(id: note.id)) != nil { kept += 1 }
        }
        return kept
    }

    /// The recording that was running when `context` went to the background and iOS ended the app,
    /// for the reopened session to carry on: the newest one a previous run left unfinished for that
    /// Build and Save Profile and never stopped. Nil when there is none.
    public func leftOpen(reopening context: LaunchContext, startedBefore launchedAt: Date) -> RecordingLeftOpen? {
        unfinishedNotes()
            .filter {
                $0.stopped != true && $0.startedAt < launchedAt && $0.gameID == context.gameID
                    && $0.buildID == context.buildID && $0.saveProfileID == context.saveProfileID
                    && assetStore.fileExists(at: unfinishedURL($0.id))
            }
            .max { $0.startedAt < $1.startedAt }
            .map { RecordingLeftOpen(id: $0.id, context: context, startedAt: $0.startedAt, fileURL: unfinishedURL($0.id)) }
    }

    private func unfinishedNotes() -> [UnfinishedRecording] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: unfinishedFolder.path) else { return [] }
        return names.compactMap { name in
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))),
                  let data = try? assetStore.readData(at: noteURL(id)) else { return nil }
            return try? JSONDecoder().decode(UnfinishedRecording.self, from: data)
        }
    }

    private var unfinishedFolder: URL {
        assetStore.rootURL.appendingPathComponent("UnfinishedRecordings", isDirectory: true)
    }

    private func unfinishedURL(_ id: UUID) -> URL {
        unfinishedFolder.appendingPathComponent("\(id.uuidString.lowercased()).\(CaptureKind.recording.fileExtension)")
    }

    private func noteURL(_ id: UUID) -> URL {
        unfinishedFolder.appendingPathComponent("\(id.uuidString.lowercased()).json")
    }

    private func removeUnfinished(_ id: UUID) {
        try? assetStore.removeIfExists(unfinishedURL(id))
        try? assetStore.removeIfExists(noteURL(id))
    }

    /// The recording's file, to read or export.
    public func recordingURL(for capture: Capture) throws -> URL {
        guard let asset = try assets.fetchAsset(id: capture.assetID) else { throw LibraryDeletionError.captureNotFound(capture.id) }
        return try assetStore.managedURL(relativePath: asset.relativePath)
    }
}

/// A library recording that was running when its game went to the background and iOS ended the
/// app. The reopened session carries it on only when it resumed from an Auto State taken after the
/// recording started, so the recording runs on from where the game left off; otherwise it is kept
/// in Captures as it stands.
public struct RecordingLeftOpen: Equatable, Sendable {
    public let id: UUID
    public let context: LaunchContext
    public let startedAt: Date
    /// The file to append to.
    public let fileURL: URL

    public init(id: UUID, context: LaunchContext, startedAt: Date, fileURL: URL) {
        self.id = id
        self.context = context
        self.startedAt = startedAt
        self.fileURL = fileURL
    }

    /// Whether a session started for `launched`, which resumed from `restored`, carries this
    /// recording on. Nil means the session booted without a state.
    public func continues(in launched: LaunchContext, restoring restored: SaveState?) -> Bool {
        guard let restored, restored.kind == .auto, launched == context,
              restored.buildID == context.buildID, restored.saveProfileID == context.saveProfileID else { return false }
        return startedAt < restored.createdAt
    }
}

/// The Game, Build and Save Profile an unfinished library recording belongs to.
private struct UnfinishedRecording: Codable {
    let id: UUID
    let gameID: UUID
    let buildID: UUID?
    let saveProfileID: UUID?
    let startedAt: Date
    /// Set once the recording stops, so one whose copy into Captures fails is never carried on.
    var stopped: Bool?
}
