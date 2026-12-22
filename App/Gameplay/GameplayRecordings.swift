import EmulationCore
import EmulatorApplication
import EmulatorDomain
import Foundation
import QuickPlay

/// Records gameplay from the frame loop. While a game runs it keeps the last few seconds, so a
/// recording can start a little before the player asked for it. Encoding and file writes run on
/// the recorder's own queue, in order; the frame loop only waits when that queue falls well
/// behind, as it can at unlimited fast-forward.
final class GameplayRecordings: @unchecked Sendable {
    /// How much gameplay the recent buffer keeps.
    static let recentNanoseconds: UInt64 = 10_000_000_000
    /// Frames between states, so memory readouts can start from close to any point.
    static let framesPerState = 120
    /// Room a recording needs above the free-space floor to start: the recent buffer, a few MB,
    /// and some minutes of recording after it.
    static let startingRoomBytes: Int64 = 64 << 20

    /// Where a recording lives while it runs, and what becomes of it once it stops.
    struct Destination: Sendable {
        /// The file to write the recording with this ID, started at this time, to.
        let fileURL: @Sendable (UUID, Date) throws -> URL
        /// Keeps the finished file, dated when the recording started.
        let keep: @Sendable (URL, UUID, Date) throws -> Void
        /// Removes a file that holds nothing worth keeping.
        let discard: @Sendable (URL) -> Void
        /// Shown when a recording is kept.
        let keptMessage: String
    }

    enum Outcome: Sendable {
        case kept(message: String)
        /// Stopped before a whole frame was recorded.
        case empty
        case failed
    }

    let destination: Destination
    private let queue = DispatchQueue(label: "Gameplay.Recording", qos: .utility)
    /// Bounds the frames waiting for the queue.
    private let waiting = DispatchSemaphore(value: 60)
    private let lock = NSLock()

    /// Guarded by `lock`.
    private var stateRequested = true
    private var recordingSnapshot: (startedAt: Date, nanoseconds: UInt64, reachedLimit: Bool)?
    private var recentSnapshot: UInt64 = 0
    /// Called on the queue when a recording fails mid-way. Guarded by `lock`.
    private var onFailure: (@Sendable () -> Void)?

    /// Read and written on the driver queue only.
    private var framesSinceState = 0

    /// Read and written on the queue only.
    private let recorder: GameplayRecorder
    private var current: (id: UUID, url: URL, file: FileHandle, startedAt: Date)?
    /// After a failed write the file keeps the chunks it has; one written after a gap would be lost
    /// anyway, since a reader stops at the first damaged chunk.
    private var writeFailed = false
    /// A recording that starts without the recent buffer opens on the frame that brings the state
    /// asked for when it started. Frames already on their way are left out.
    private var waitingForState = false

    /// The recording to carry on when the game opens. Main thread only.
    private var leftOpen: RecordingLeftOpen?

    init(
        destination: Destination, sampleRate: Int, buttons: GameplayRecordingButtons = .gameBoy,
        continuing leftOpen: RecordingLeftOpen? = nil
    ) {
        self.destination = destination
        self.leftOpen = leftOpen
        recorder = GameplayRecorder(
            header: GameplayRecordingHeader(sampleRate: sampleRate), buttons: buttons,
            recentNanoseconds: Self.recentNanoseconds
        )
    }

    // MARK: Driver queue

    /// Whether the next frame should carry the core's state from before it runs.
    func wantsState() -> Bool {
        let requested = lock.withLock { () -> Bool in
            defer { stateRequested = false }
            return stateRequested
        }
        return requested || framesSinceState >= Self.framesPerState
    }

    func append(_ frame: RecordedFrame) {
        framesSinceState = frame.state == nil ? framesSinceState + 1 : 1
        if waiting.wait(timeout: .now()) == .timedOut {
            // A semaphore lends the frame loop's priority to nothing, so a full queue would hold
            // the game behind work running at utility priority. Waiting on the queue itself lends it.
            queue.sync {}
            waiting.wait()
        }
        queue.async { [self] in
            defer { waiting.signal() }
            if waitingForState {
                guard frame.state != nil else { return }
                waitingForState = false
            }
            do {
                write(try recorder.append(frame))
            } catch {
                fail()
            }
            publish()
        }
    }

    // MARK: Any thread

    /// The next frame carries a state, because the game jumped: a state loaded or the game
    /// restarted.
    func requestState() {
        lock.withLock { stateRequested = true }
    }

    /// Emulated time recorded so far, or nil when nothing is recording.
    var recordedNanoseconds: UInt64? { lock.withLock { recordingSnapshot?.nanoseconds } }

    /// The recording holds as much as its limit allows and takes no more frames.
    var reachedLimit: Bool { lock.withLock { recordingSnapshot?.reachedLimit ?? false } }

    /// Emulated time a recording started now could begin before this moment.
    var recentAvailableNanoseconds: UInt64 { lock.withLock { recentSnapshot } }

    // MARK: Main thread

    /// Starts recording, from the recent gameplay when `includingRecent`, holding at most
    /// `limitNanoseconds` of play. `onFailure` is called once if writing fails before the recording
    /// stops; what was written so far is kept.
    func start(includingRecent: Bool, limitNanoseconds: UInt64?, onFailure: @escaping @Sendable () -> Void) throws {
        let id = UUID()
        let startedAt = Date()
        let url = try destination.fileURL(id, startedAt)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard try MeasureLibraryStorage.leavesRoom(for: Self.startingRoomBytes, onVolumeOf: url.deletingLastPathComponent()) else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let file = try FileHandle(forWritingTo: url)
        lock.withLock {
            self.onFailure = onFailure
            recordingSnapshot = (startedAt, 0, false)
        }
        queue.async { [self] in
            current = (id, url, file, startedAt)
            writeFailed = false
            do {
                recorder.limitNanoseconds = limitNanoseconds
                let bytes = try recorder.start(includingRecent: includingRecent)
                if !includingRecent { waitingForState = true }
                write(bytes)
            } catch {
                fail()
            }
            publish()
        }
        // Asked for after the start is queued, so the frame that brings the state is queued behind
        // it, and the recording opens on the next frame however far behind this queue runs. Asked
        // for before, a frame could take the state ahead of the start and leave the recording
        // waiting for one that never comes.
        if !includingRecent { requestState() }
    }

    /// Carries on the recording this game was making when iOS ended the app in the background, from
    /// the last whole chunk in its file, with its time so far. It picks up on the next frame, which
    /// brings a state. Returns whether a recording carries on; one whose file can't be opened is
    /// kept as a stopped recording would be. Call before the game runs.
    func continueLeftOpen(limitNanoseconds: UInt64?, onFailure: @escaping @Sendable () -> Void) -> Bool {
        guard let leftOpen else { return false }
        self.leftOpen = nil
        lock.withLock {
            self.onFailure = onFailure
            recordingSnapshot = (leftOpen.startedAt, 0, false)
        }
        let resumed = queue.sync { [self] () -> Bool in
            do {
                recorder.limitNanoseconds = limitNanoseconds
                let file = try recorder.resume(fileAt: leftOpen.fileURL)
                current = (leftOpen.id, leftOpen.fileURL, file, leftOpen.startedAt)
                writeFailed = false
                waitingForState = true
                publish()
                return true
            } catch {
                return false
            }
        }
        guard resumed else {
            lock.withLock {
                self.onFailure = nil
                recordingSnapshot = nil
            }
            queue.async { [destination] in
                do {
                    try destination.keep(leftOpen.fileURL, leftOpen.id, leftOpen.startedAt)
                } catch RecordingCapturesError.emptyRecording {
                    destination.discard(leftOpen.fileURL)
                } catch {
                    // A library recording stays where it was written, and the next launch keeps it.
                }
            }
            return false
        }
        requestState()
        return true
    }

    /// Writes the frames recorded so far before the app is suspended, where iOS can end it without
    /// warning, and asks for a state so the recording picks up from one when the game returns.
    func writeOpenChunk() {
        let recording = queue.sync { [self] () -> Bool in
            guard current != nil else { return false }
            do {
                write(try recorder.finishChunk())
            } catch {
                fail()
            }
            return true
        }
        if recording { requestState() }
    }

    /// Stops recording and keeps what was recorded, then calls `completion` on the main thread.
    func stop(completion: @escaping @Sendable (Outcome) -> Void) {
        // The player is waiting on this, and a paused game has no frame loop to lend the queue its
        // priority, so at utility priority a busy device could leave the recording unsaved for as
        // long as it stays busy. The queue has a priority of its own, so it ignores the caller's
        // unless the block enforces one; enforced, it also speeds the frames queued ahead.
        queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
            let outcome = finishRecording()
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    /// Stops any recording and keeps it before returning, for a game that is closing. Quick Play's
    /// Add to Library reads the session's recordings next.
    @discardableResult
    func finish() -> Outcome? {
        queue.sync { current == nil ? nil : finishRecording() }
    }

    // MARK: Queue

    private func finishRecording() -> Outcome {
        guard let current else { return .failed }
        // The outcome says how it went.
        lock.withLock { onFailure = nil }
        waitingForState = false
        do {
            write(try recorder.stop())
        } catch {
            writeFailed = true
            recorder.reset()
        }
        self.current = nil
        let wrote = !writeFailed
        try? current.file.close()
        lock.withLock { recordingSnapshot = nil }
        publish()
        do {
            try destination.keep(current.url, current.id, current.startedAt)
            return .kept(message: wrote ? destination.keptMessage : "Recording kept without its last moments, which couldn’t be written. Free up space on your iPhone.")
        } catch RecordingCapturesError.emptyRecording {
            destination.discard(current.url)
            return wrote ? .empty : .failed
        } catch {
            return .failed
        }
    }

    /// Appends to the recording's file, unless an earlier write failed. A write that would leave
    /// too little free space fails too, so a long recording can't crowd out battery saves.
    private func write(_ bytes: Data) {
        guard !bytes.isEmpty, let current, !writeFailed else { return }
        do {
            guard try MeasureLibraryStorage.leavesRoom(for: Int64(bytes.count), onVolumeOf: current.url) else { return fail() }
            try current.file.write(contentsOf: bytes)
        } catch {
            fail()
        }
    }

    /// Stops writing after a failure, keeping the file as it stands, and reports it once.
    private func fail() {
        guard current != nil else {
            // A failure outside a recording only costs the recent buffer.
            recorder.reset()
            return
        }
        writeFailed = true
        let report = lock.withLock { () -> (@Sendable () -> Void)? in
            defer { onFailure = nil }
            return onFailure
        }
        report?()
    }

    private func publish() {
        let recorded = recorder.recordedNanoseconds
        let recent = recorder.recentAvailableNanoseconds
        let reachedLimit = recorder.reachedLimit
        lock.withLock {
            if let snapshot = recordingSnapshot { recordingSnapshot = (snapshot.startedAt, recorded, reachedLimit) }
            recentSnapshot = recorder.isRecording ? 0 : recent
        }
    }
}

extension GameplayRecordings {
    /// Records into a library Game's Captures. A recording is written beside them while it runs and
    /// copied in when it stops; one the app never finished is kept at the next launch, or carried on
    /// as `continuing` by the session it was left open in.
    static func library(
        captures: RecordingCaptures, context: LaunchContext, buttons: GameplayRecordingButtons,
        continuing leftOpen: RecordingLeftOpen? = nil
    ) -> GameplayRecordings {
        GameplayRecordings(
            destination: Destination(
                fileURL: { id, startedAt in
                    try captures.beginRecording(
                        id: id, gameID: context.gameID, buildID: context.buildID,
                        saveProfileID: context.saveProfileID, startedAt: startedAt
                    )
                },
                keep: { _, id, _ in _ = try captures.finishRecording(id: id) },
                // Finishing already removes a recording with nothing in it.
                discard: { _ in },
                keptMessage: "Recording saved to this Game’s Captures."
            ),
            sampleRate: AudioOutputEngine.sampleRate,
            buttons: buttons,
            continuing: leftOpen
        )
    }

    /// Records into the Quick Play session's folder, which keeps a recording only if the game is
    /// added to the library.
    static func quickPlay(session: QuickPlaySession, files: any AssetStore) -> GameplayRecordings {
        let recordings = QuickPlayRecordings(session: session, files: files)
        return GameplayRecordings(
            destination: Destination(
                fileURL: { id, _ in recordings.url(for: id) },
                keep: { url, _, _ in
                    let reader = try GameplayRecordingReader(data: Data(contentsOf: url, options: .mappedIfSafe))
                    guard reader.frameCount > 0 else { throw RecordingCapturesError.emptyRecording }
                },
                discard: { url in try? files.removeIfExists(url) },
                keptMessage: "Recording kept. Add the game to your library to keep it in its Captures."
            ),
            sampleRate: AudioOutputEngine.sampleRate,
            buttons: session.system == .gameBoyAdvance ? .gameBoyAdvance : .gameBoy
        )
    }
}
