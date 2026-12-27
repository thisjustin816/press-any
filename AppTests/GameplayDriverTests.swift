import EmulationCore
import EmulatorDomain
import EmulatorApplication
import Foundation
import XCTest
@testable import PressAny

final class GameplayDriverTests: XCTestCase {
    func testPrinterFailureReportsAnErrorAndFramesContinueToDeliverTheNextPrint() throws {
        let runtime = PrinterTestRuntime()
        let recorder = PrinterRecorder()
        let refreshes = ManualRefreshes()
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(),
            makeRefreshes: { refreshes.attach($0) })
        driver.onPrinterOutput = { recorder.record($0) }
        driver.onPrinterError = { _ in recorder.recordError() }
        driver.onPrinterActivity = { recorder.recordActivity($0) }
        driver.start()
        defer { runtime.allowSaveToFinish.signal(); driver.stop() }
        XCTAssertTrue(refreshes.send(until: { recorder.receivedPrint && recorder.activities == [.receiving, .printing, .idle] }))
        XCTAssertEqual(recorder.errors, 1)
        XCTAssertTrue(driver.isRunning)
    }

    func testCameraSensorUpdatesLeaveAHeldCaptureUntilExplicitlyCleared() throws {
        let runtime = BlockingSaveRuntime()
        let refreshes = ManualRefreshes()
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(),
            makeRefreshes: { refreshes.attach($0) })
        let buffer = CameraFrameBuffer()
        let generation = buffer.begin()
        let frame = try CameraFrame(luminance: Data(repeating: 76, count: 128 * 112))
        buffer.store(frame, generation: generation)
        driver.cameraFrames = buffer
        driver.start()
        defer {
            runtime.allowSaveToFinish.signal()
            driver.stop()
        }
        XCTAssertTrue(refreshes.send(until: { runtime.sensorAtLastFrame == frame }))
        let before = runtime.frameCount
        buffer.clear()
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount > before }))
        XCTAssertEqual(runtime.sensorAtLastFrame, frame, "a pause must not replace an RGB sequence's frozen source")
        try driver.clearCameraFrame()
        let clearedAt = runtime.frameCount
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount > clearedAt && runtime.sensorAtLastFrame == nil }))
    }

    func testTheNewestOfOppositeDirectionsWinsAcrossTouchAndController() {
        let input = GameplayInputAccumulator()
        input.setTouch(EmulatorInputState(right: true, a: true))
        input.setController(EmulatorInputState(left: true))
        XCTAssertEqual(input.current(), EmulatorInputState(left: true, a: true))
        input.resetController()
        XCTAssertEqual(input.current(), EmulatorInputState(right: true, a: true))
        input.resetTouch()
        XCTAssertEqual(input.current(), EmulatorInputState())
    }

    func testRecordingKeepsEachFrameWithItsButtonsAndSoundStartingOnAState() throws {
        let runtime = RecordingTestRuntime()
        let refreshes = ManualRefreshes()
        let input = GameplayInputAccumulator()
        input.setTouch(EmulatorInputState(a: true, l: true, r: true))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in folder.appendingPathComponent("\(id.uuidString).recording") },
                keep: { _, _, _ in },
                discard: { _ in },
                keptMessage: "Kept"
            ),
            sampleRate: 48_000,
            buttons: .gameBoyAdvance
        )
        let driver = GameplayDriver(runtime: runtime, input: input, makeRefreshes: { refreshes.attach($0) })
        driver.recordings = recordings
        driver.start()
        defer { driver.stop() }
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= 10 }))
        let startedAt = runtime.frameCount
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        // Only a frame already running at the start is left out, so this doesn't wait on the
        // recording queue.
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= startedAt + 11 }))
        driver.stop()

        guard case .kept = try XCTUnwrap(recordings.finish()) else { return XCTFail("the recording wasn't kept") }
        XCTAssertNil(recordings.recordedNanoseconds)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let reader = try GameplayRecordingReader(data: Data(contentsOf: file))
        var frames: [RecordedFrame] = []
        try reader.forEachFrame { frames.append($0) }
        let first = try XCTUnwrap(frames.first)
        let numbers = frames.map { Int($0.video.bgra8888[0]) }
        XCTAssertGreaterThan(numbers[0], startedAt, "frames from before the start belong to the recent buffer")
        XCTAssertEqual(numbers, Array(numbers[0]..<(numbers[0] + frames.count)), "no frame is left out once recording begins")
        XCTAssertEqual(first.state, RecordingTestRuntime.state(afterFrames: numbers[0] - 1), "the state is from before the first frame ran")
        XCTAssertTrue(frames.dropFirst().allSatisfy { $0.state == nil })
        XCTAssertTrue(frames.allSatisfy { $0.input == EmulatorInputState(a: true, l: true, r: true) })
        XCTAssertTrue(frames.allSatisfy { $0.samples == [StereoSample(left: 1, right: -1)] })
    }

    func testStoppingARecordingKeepsItAtThePlayersPriorityNotTheQueues() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = DispatchSemaphore(value: 0)
        let priority = Counter()
        let recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in folder.appendingPathComponent("\(id.uuidString).recording") },
                keep: { _, _, _ in
                    if qos_class_self().rawValue >= QOS_CLASS_USER_INITIATED.rawValue { priority.increment() }
                    kept.signal()
                },
                discard: { _ in },
                keptMessage: "Kept"
            ),
            sampleRate: 48_000
        )
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        recordings.stop { _ in }
        XCTAssertEqual(kept.wait(timeout: .now() + 10), .success)
        XCTAssertEqual(priority.value, 1, "nothing lends a paused game's recording queue priority, so the stop brings its own")
    }

    func testARecordingOpensOnTheNextFrameWhileItsQueueIsBehind() throws {
        let runtime = RecordingTestRuntime()
        let refreshes = ManualRefreshes()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stalled = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let keeps = Counter(), files = URLList()
        let recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in files.add(folder.appendingPathComponent("\(id.uuidString).recording")) },
                // Keeping runs on the recording queue, so holding the first keep holds the queue.
                keep: { _, _, _ in
                    keeps.increment()
                    if keeps.value == 1 {
                        stalled.signal()
                        release.wait()
                    }
                },
                discard: { _ in },
                keptMessage: "Kept"
            ),
            sampleRate: 48_000
        )
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), makeRefreshes: { refreshes.attach($0) })
        driver.recordings = recordings
        driver.start()
        defer {
            release.signal()
            driver.stop()
        }
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= 10 }))
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        recordings.stop { _ in }
        XCTAssertEqual(stalled.wait(timeout: .now() + 10), .success)

        let startedAt = runtime.frameCount
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= startedAt + 11 }))
        driver.stop()
        release.signal()

        guard case .kept = try XCTUnwrap(recordings.finish()) else { return XCTFail("the recording wasn't kept") }
        let reader = try GameplayRecordingReader(data: Data(contentsOf: XCTUnwrap(files.last)))
        var frames: [RecordedFrame] = []
        try reader.forEachFrame { frames.append($0) }
        XCTAssertGreaterThanOrEqual(frames.count, 10, "every frame after the start is recorded")
        XCTAssertNotNil(frames.first?.state)
    }

    func testAFullRecordingQueueHoldsTheGameUntilItCatchesUpAndKeepsEveryFrame() throws {
        let runtime = RecordingTestRuntime()
        let refreshes = ManualRefreshes()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stalled = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let keeps = Counter(), files = URLList()
        // The steps below wait on three threads, and only the waits with a deadline can fail. The
        // times say which step a slow run spent its time in, including the ones that can't fail.
        let timeline = Timeline()
        defer { timeline.attach(to: self) }
        let recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in
                    timeline.mark("start asks for its file")
                    return files.add(folder.appendingPathComponent("\(id.uuidString).recording"))
                },
                keep: { _, _, _ in
                    keeps.increment()
                    timeline.mark("keep \(keeps.value) runs on the recording queue")
                    if keeps.value == 1 {
                        stalled.signal()
                        release.wait()
                    }
                },
                discard: { _ in },
                keptMessage: "Kept"
            ),
            sampleRate: 48_000
        )
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), makeRefreshes: { refreshes.attach($0) })
        driver.recordings = recordings
        driver.start()
        defer {
            release.signal()
            driver.stop()
        }
        timeline.mark("driver started")
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= 10 }))
        // The recent buffer only has time in it once the recording queue has taken a frame.
        timeline.mark("10 frames ran, the recording queue has taken \(recordings.recentAvailableNanoseconds) ns of them")
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        timeline.mark("first start returned")
        recordings.stop { _ in }
        XCTAssertEqual(stalled.wait(timeout: .now() + 10), .success)
        timeline.mark("waited for the first keep")
        let startedAt = runtime.frameCount
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        timeline.mark("second start returned")

        // The queue takes 60 frames, so the next one runs and then waits for room.
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= startedAt + 61 }))
        timeline.mark("waited for frame 61, at frame \(runtime.frameCount - startedAt)")
        Thread.sleep(forTimeInterval: 0.3)
        let held = runtime.frameCount
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(runtime.frameCount, held, "the game waits while the queue is full")
        XCTAssertLessThanOrEqual(held, startedAt + 62)
        timeline.mark("checked the game is held")
        release.signal()
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= startedAt + 70 }))
        timeline.mark("waited for frame 70, at frame \(runtime.frameCount - startedAt)")
        driver.stop()
        timeline.mark("driver stopped")

        let outcome = recordings.finish()
        timeline.mark("recording finished")
        guard case .kept = try XCTUnwrap(outcome) else { return XCTFail("the recording wasn't kept") }
        let reader = try GameplayRecordingReader(data: Data(contentsOf: XCTUnwrap(files.last)))
        var frames: [RecordedFrame] = []
        try reader.forEachFrame { frames.append($0) }
        let numbers = frames.map { Int($0.video.bgra8888[0]) }
        XCTAssertGreaterThanOrEqual(frames.count, 69)
        // Refreshes sent while the game waited can run many frames once it resumes, and the test
        // runtime numbers frames in one byte.
        XCTAssertEqual(numbers, (0..<frames.count).map { (numbers[0] + $0) % 256 }, "no frame is lost while the game waits")
    }

    func testGoingToTheBackgroundWritesEveryRecordedFrameBeforeTheAppCanBeEnded() throws {
        let runtime = RecordingTestRuntime()
        let refreshes = ManualRefreshes()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = URLList()
        let recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in files.add(folder.appendingPathComponent("\(id.uuidString).recording")) },
                keep: { _, _, _ in },
                discard: { _ in },
                keptMessage: "Kept"
            ),
            sampleRate: 48_000
        )
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), makeRefreshes: { refreshes.attach($0) })
        driver.recordings = recordings
        driver.start()
        defer { driver.stop() }
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= 10 }))
        let startedAt = runtime.frameCount
        try recordings.start(includingRecent: false, limitNanoseconds: nil) {}
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= startedAt + 21 }))
        driver.stop()

        recordings.writeOpenChunk()

        // Read while still recording, as the file is left when iOS ends the app.
        let reader = try GameplayRecordingReader(data: Data(contentsOf: XCTUnwrap(files.last)))
        var frames: [RecordedFrame] = []
        try reader.forEachFrame { frames.append($0) }
        XCTAssertGreaterThanOrEqual(frames.count, 20, "the frames recorded so far are in the file")
        XCTAssertNotNil(recordings.recordedNanoseconds, "the recording carries on")
    }

    func testARecordingLeftOpenWhenTheAppEndedCarriesOnInItsFileFromAState() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = URLList()
        let destination = GameplayRecordings.Destination(
            fileURL: { id, _ in files.add(folder.appendingPathComponent("\(id.uuidString).recording")) },
            keep: { _, _, _ in },
            discard: { _ in },
            keptMessage: "Kept"
        )
        let firstRuntime = RecordingTestRuntime()
        let firstRefreshes = ManualRefreshes()
        let first = GameplayRecordings(destination: destination, sampleRate: 48_000)
        let firstDriver = GameplayDriver(runtime: firstRuntime, input: GameplayInputAccumulator(), makeRefreshes: { firstRefreshes.attach($0) })
        firstDriver.recordings = first
        firstDriver.start()
        XCTAssertTrue(firstRefreshes.send(until: { firstRuntime.frameCount >= 10 }))
        let startedAt = firstRuntime.frameCount
        try first.start(includingRecent: false, limitNanoseconds: nil) {}
        XCTAssertTrue(firstRefreshes.send(until: { firstRuntime.frameCount >= startedAt + 21 }))
        firstDriver.stop()
        first.writeOpenChunk()
        // iOS ends the app here: the recording is never stopped.
        let url = try XCTUnwrap(files.last)
        let before = try GameplayRecordingReader(data: Data(contentsOf: url))
        let id = try XCTUnwrap(UUID(uuidString: url.deletingPathExtension().lastPathComponent))

        let runtime = RecordingTestRuntime()
        let refreshes = ManualRefreshes()
        let leftOpen = RecordingLeftOpen(
            id: id, context: LaunchContext(gameID: UUID(), buildID: UUID(), saveProfileID: UUID()),
            startedAt: Date(), fileURL: url
        )
        let recordings = GameplayRecordings(destination: destination, sampleRate: 48_000, continuing: leftOpen)
        XCTAssertTrue(recordings.continueLeftOpen(limitNanoseconds: nil) {})
        XCTAssertEqual(recordings.recordedNanoseconds, before.durationNanoseconds, "the time counts on from the file's")
        XCTAssertFalse(recordings.continueLeftOpen(limitNanoseconds: nil) {}, "it carries on once")
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), makeRefreshes: { refreshes.attach($0) })
        driver.recordings = recordings
        driver.start()
        defer { driver.stop() }
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount >= 11 }))
        driver.stop()

        guard case .kept = try XCTUnwrap(recordings.finish()) else { return XCTFail("the recording wasn't kept") }
        XCTAssertEqual(files.last, url, "no new file is started")
        var earlier: [RecordedFrame] = []
        try before.forEachFrame { earlier.append($0) }
        var frames: [RecordedFrame] = []
        try GameplayRecordingReader(data: Data(contentsOf: url)).forEachFrame { frames.append($0) }
        XCTAssertEqual(Array(frames.prefix(earlier.count)), earlier, "what was written before the app ended is kept")
        let resumed = frames.dropFirst(earlier.count)
        let numbers = resumed.map { Int($0.video.bgra8888[0]) }
        XCTAssertGreaterThanOrEqual(numbers.count, 10)
        XCTAssertEqual(numbers, Array(1...max(numbers.count, 1)), "the reopened game's frames follow, from its first")
        XCTAssertEqual(resumed.first?.state, RecordingTestRuntime.state(afterFrames: 0), "and start on a state")
    }

    func testTimedStateUsesSaveQueueAndFramesContinueDuringTheWrite() throws {
        let runtime = BlockingTimedStateRuntime()
        let refreshes = ManualRefreshes()
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), savePollNanoseconds: 1,
            makeRefreshes: { refreshes.attach($0) })
        driver.start()
        defer {
            runtime.allowSaveToFinish.signal()
            driver.stop()
        }
        XCTAssertEqual(runtime.intervalResets, 1)
        XCTAssertTrue(refreshes.send(within: ManualRefreshes.saveQueueSeconds, until: { runtime.saveStarted.wait(timeout: .now()) == .success }))
        XCTAssertFalse(runtime.timedWriteOnMainThread)
        let before = runtime.frameCount
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount > before }))
        runtime.allowSaveToFinish.signal()
        driver.stop()
        driver.start()
        XCTAssertEqual(runtime.intervalResets, 2, "a menu or sheet restarts the interval")
    }

    func testTheDriverAnnouncesAReadyMigrationOnceAfterTheBatteryIsWritten() throws {
        let runtime = BlockingSaveRuntime()
        let refreshes = ManualRefreshes()
        let announcements = Counter()
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), savePollNanoseconds: 1,
            makeRefreshes: { refreshes.attach($0) })
        driver.onMigrationReady = { announcements.increment() }
        driver.start()
        defer {
            runtime.allowSaveToFinish.signal()
            driver.stop()
        }
        XCTAssertTrue(refreshes.send(within: ManualRefreshes.saveQueueSeconds, until: { runtime.saveStarted.wait(timeout: .now()) == .success }))
        XCTAssertEqual(announcements.value, 0, "not before the write finishes")
        runtime.allowSaveToFinish.signal()
        XCTAssertTrue(refreshes.send(within: ManualRefreshes.saveQueueSeconds, until: { announcements.value == 1 }))
        let frames = runtime.frameCount
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount > frames + 30 }))
        XCTAssertEqual(announcements.value, 1, "the runtime says it's due once, and the driver passes that on")
    }

    func testPeriodicSaveDoesNotBlockFramePacing() throws {
        let runtime = BlockingSaveRuntime()
        let refreshes = ManualRefreshes()
        let driver = GameplayDriver(
            runtime: runtime,
            input: GameplayInputAccumulator(),
            savePollNanoseconds: 1,
            makeRefreshes: { refreshes.attach($0) }
        )
        driver.start()
        defer {
            runtime.allowSaveToFinish.signal()
            driver.stop()
        }
        // The test sends its own refreshes, so it doesn't depend on when a busy simulator's display
        // link starts. What it checks is that frames keep coming while the save is held.
        XCTAssertTrue(refreshes.send(within: ManualRefreshes.saveQueueSeconds, until: { runtime.saveStarted.wait(timeout: .now()) == .success }))
        let framesBeforeWait = runtime.frameCount
        XCTAssertTrue(refreshes.send(until: { runtime.frameCount > framesBeforeWait }))
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

private final class URLList: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    var last: URL? { lock.withLock { urls.last } }
    func add(_ url: URL) -> URL { lock.withLock { urls.append(url) }; return url }
}

/// When each step of a test happened, in seconds from its start, on whichever thread reached it.
private final class Timeline: @unchecked Sendable {
    private let lock = NSLock()
    private let began = DispatchTime.now().uptimeNanoseconds
    private var lines: [String] = []

    func mark(_ step: String) {
        let seconds = Double(DispatchTime.now().uptimeNanoseconds - began) / 1_000_000_000
        let thread = Thread.isMainThread ? "main" : "queue"
        lock.withLock { lines.append("\(String(format: "%7.3f", seconds)) s  \(thread)  \(step)") }
    }

    /// Puts the times in the test log and in the result bundle, whether or not the test passed.
    func attach(to test: XCTestCase) {
        let text = lock.withLock { lines.joined(separator: "\n") }
        print("Timeline of \(test.name):\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = "Timeline"
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}

/// Stands in for the display link: each `send` reports one 60 Hz refresh.
private final class ManualRefreshes: DisplayRefreshSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: DisplayRefreshHandler?
    private var cancelled = false

    func attach(_ handler: @escaping DisplayRefreshHandler) -> any DisplayRefreshSource {
        lock.withLock {
            self.handler = handler
            cancelled = false
        }
        return self
    }

    func start() {}

    func cancel() {
        lock.withLock { cancelled = true }
    }

    /// How long to wait for the save queue. It runs at utility priority and nothing in a test
    /// lends it more, so a busy simulator can leave it waiting far longer than the frame loop. The
    /// tests check what happens around a save, not how soon it starts.
    static let saveQueueSeconds: TimeInterval = 60

    /// Sends refreshes until `condition` holds, for up to `seconds`, and returns whether it did.
    func send(within seconds: TimeInterval = 10, until condition: () -> Bool) -> Bool {
        let interval: UInt64 = 16_742_706
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            lock.withLock { if !cancelled { handler?(interval, interval) } }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return condition()
    }
}

private class BlockingSaveRuntime: GameplayRuntime, @unchecked Sendable {
    let saveStarted = DispatchSemaphore(value: 0)
    let allowSaveToFinish = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var frames = 0
    private var hasBlockedSave = false
    private var sensor: CameraFrame?
    private var frameSensor: CameraFrame?
    var sensorAtLastFrame: CameraFrame? { lock.withLock { frameSensor } }

    func setCameraFrame(_ frame: CameraFrame?) throws { lock.withLock { sensor = frame } }

    var currentFrame: EmulatorVideoFrame?
    var playtimeSeconds: Double { 0 }
    var frameCount: Int { lock.withLock { frames } }

    func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        lock.withLock {
            frames += 1
            frameSensor = sensor
        }
        return EmulatorVideoFrame(width: 1, height: 1, bgra8888: Data(repeating: 0, count: 4), emulatedNanoseconds: 1)
    }

    func drainAudio(maxFrames: Int) throws -> [StereoSample] { [] }
    func serializedState() throws -> Data { Data() }
    func setSpeed(_ speed: EmulationSpeed) throws {}
    func setButtonBounce(_ enabled: Bool) throws {}
    func setSuperGameBoyBorder(_ enabled: Bool) throws {}
    func setAudioFilter(_ filter: AudioFilter) throws {}
    func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? { nil }
    func drainPrinterOutput() throws -> [PrinterOutput] { [] }
    func printerActivity() throws -> PrinterActivity { .idle }
    func consumeRumbleAmplitude() throws -> Double { 0 }
    func pause() throws {}
    func resume() throws {}
    func background() throws {}
    func foreground(policy: AutoResumePolicy) throws -> Bool { true }
    func stop(createAutoState: Bool) throws {}
    func stop(createAutoState: Bool, discardUnsaved: Bool) throws {}
    func restart() throws {}

    private var noticePending = true
    func migrationNoticeDue() -> Bool { lock.withLock { defer { noticePending = false }; return noticePending } }

    func flushBatteryIfChanged() throws -> Bool {
        let shouldBlock = lock.withLock {
            guard !hasBlockedSave else { return false }
            hasBlockedSave = true
            return true
        }
        if shouldBlock {
            saveStarted.signal()
            allowSaveToFinish.wait()
        }
        return true
    }
}

private final class BlockingTimedStateRuntime: BlockingSaveRuntime, SaveStateRuntime, @unchecked Sendable {
    private let timedLock = NSLock()
    private var resets = 0
    private var wroteOnMain = false
    var intervalResets: Int { timedLock.withLock { resets } }
    var timedWriteOnMainThread: Bool { timedLock.withLock { wroteOnMain } }

    func resetTimedStateInterval() { timedLock.withLock { resets += 1 } }
    func saveTimedStateIfDue() throws -> Bool {
        timedLock.withLock { wroteOnMain = Thread.isMainThread }
        return try super.flushBatteryIfChanged()
    }
    override func flushBatteryIfChanged() throws -> Bool { false }
    func saveCrashRecoveryIfDue() throws -> Bool { false }
    func saveStates() throws -> [SaveState] { [] }
    func saveManualState(label: String?) throws -> SaveState { throw NotSupported() }
    func saveQuickState() throws -> SaveState { throw NotSupported() }
    func saveSlotState(slot: Int) throws -> SaveState { throw NotSupported() }
    func loadState(_ saveState: SaveState) throws {}
    func undoLoadingState() throws {}
    func loadingWouldRollBackSave(_ saveState: SaveState) throws -> Bool { false }
    func loadStateKeepingCopy(_ saveState: SaveState) throws -> SaveProfile? { throw NotSupported() }
    func thumbnailData(for state: SaveState) -> Data? { nil }
    private struct NotSupported: Error {}
}

private final class PrinterTestRuntime: BlockingSaveRuntime, @unchecked Sendable {
    private var calls = 0
    override func printerActivity() throws -> PrinterActivity {
        switch calls {
        case 0: .receiving
        case 1: .printing
        default: .idle
        }
    }
    override func drainPrinterOutput() throws -> [PrinterOutput] {
        calls += 1
        if calls == 1 { throw TestError.queueFull }
        if calls == 2 {
            return [try PrinterOutput(height: 1, luminance: Data(count: 160), topMargin: 1, bottomMargin: 3, exposure: 64)]
        }
        return []
    }
    private enum TestError: Error { case queueFull }
}

private final class PrinterRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var prints: [PrinterOutput] = []
    private var errorCount = 0
    private var activityValues: [PrinterActivity] = []
    var activities: [PrinterActivity] { lock.withLock { activityValues } }
    func recordActivity(_ activity: PrinterActivity) { lock.withLock { activityValues.append(activity) } }
    var receivedPrint: Bool { lock.withLock { !prints.isEmpty } }
    var errors: Int { lock.withLock { errorCount } }
    func record(_ output: [PrinterOutput]) { lock.withLock { prints += output } }
    func recordError() { lock.withLock { errorCount += 1 } }
}

/// Numbers each frame in its one pixel, and gives each frame one sample.
private final class RecordingTestRuntime: BlockingSaveRuntime, @unchecked Sendable {
    static func state(afterFrames count: Int) -> Data { Data("state \(count)".utf8) }

    override func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        _ = try super.stepFrame(input: input)
        return EmulatorVideoFrame(
            width: 1, height: 1, bgra8888: Data([UInt8(truncatingIfNeeded: frameCount), 0, 0, 255]), emulatedNanoseconds: 16_742_706
        )
    }

    override func drainAudio(maxFrames: Int) throws -> [StereoSample] { [StereoSample(left: 1, right: -1)] }
    override func serializedState() throws -> Data { Self.state(afterFrames: frameCount) }
    override func flushBatteryIfChanged() throws -> Bool { false }
}
