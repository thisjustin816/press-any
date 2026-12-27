import EmulationCore
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import UIKit
import XCTest
@testable import PressAny

final class RewindPaceTests: XCTestCase {
    func testAHeldRewindStartsAtTwiceTheSpeedAndSpeedsUpAfterThreeSeconds() {
        var pace = RewindPace()
        let refresh: UInt64 = 10_000_000
        XCTAssertEqual(pace.advance(by: refresh), 20_000_000)
        var gone: UInt64 = 20_000_000
        for _ in 1..<300 { gone += pace.advance(by: refresh) }
        XCTAssertEqual(gone, 6_000_000_000, "three seconds held goes back six")
        XCTAssertEqual(pace.advance(by: refresh), 80_000_000)
    }

    func testAStallDoesNotJumpFarBack() {
        var pace = RewindPace()
        XCTAssertEqual(pace.advance(by: 2_000_000_000), 200_000_000)
    }
}

final class SlowMotionPacingTests: XCTestCase {
    private let frame: UInt64 = 16_742_706
    private let refresh: UInt64 = 16_666_667

    func testAMinuteAtEachSpeedRunsThatShareOfTheFramesAndNormalRunsThemAll() {
        for (speed, share) in SlowMotionSpeed.allCases.map({ ($0.rawValue, $0.rawValue) }) + [(1, 1)] {
            var scheduler = FrameScheduler()
            scheduler.ranFrame(lasting: frame)
            var frames = 0
            for _ in 0..<3600 {
                scheduler.addRefresh(lasting: refresh, speed: speed)
                while scheduler.isFrameDue {
                    scheduler.ranFrame(lasting: frame)
                    frames += 1
                }
            }
            XCTAssertEqual(Double(frames), Double(3600 * refresh / frame) * share, accuracy: 2, "\(speed)")
        }
    }
}

final class RewindDriverTests: XCTestCase {
    private func makeDriver(_ runtime: RewindRuntime) -> (GameplayDriver, Refreshes) {
        let refreshes = Refreshes()
        let driver = GameplayDriver(runtime: runtime, input: GameplayInputAccumulator(), makeRefreshes: { refreshes.attach($0) })
        return (driver, refreshes)
    }

    func testHoldingRewindsWithoutPlayingAndLettingGoPlaysOn() {
        let runtime = RewindRuntime()
        let (driver, refreshes) = makeDriver(runtime)
        let sounds = Count(), rewound = Count()
        driver.onAudio = { _ in sounds.add() }
        driver.onRewound = { rewound.add() }
        driver.start()
        defer { driver.stop() }
        XCTAssertTrue(refreshes.send(until: { runtime.frames > 3 }))
        driver.setRewinding(true)
        XCTAssertTrue(refreshes.send(until: { runtime.rewinds > 0 }))
        let frames = runtime.frames, heard = sounds.value
        XCTAssertTrue(refreshes.send(until: { runtime.rewinds > 5 }))
        XCTAssertEqual(runtime.frames, frames, "no frame plays while the game rewinds")
        XCTAssertEqual(sounds.value, heard, "rewinding is silent")
        XCTAssertEqual(rewound.value, 0)
        driver.setRewinding(false)
        XCTAssertTrue(refreshes.send(until: { runtime.frames > frames + 2 }))
        XCTAssertEqual(runtime.calls, ["begin", "end"])
        XCTAssertEqual(rewound.value, 1)
    }

    func testAPausedGameRewindsWithoutPlayingAFrameAndStoppingEndsIt() {
        let runtime = RewindRuntime()
        let (driver, refreshes) = makeDriver(runtime)
        driver.setRewinding(true)
        driver.start()
        XCTAssertTrue(refreshes.send(until: { runtime.rewinds > 3 }))
        driver.stop()
        XCTAssertEqual(runtime.frames, 0)
        XCTAssertEqual(runtime.calls, ["begin", "end"])
        driver.start()
        XCTAssertTrue(refreshes.send(until: { runtime.frames > 0 }), "the next start plays")
        driver.stop()
    }

    func testGoingBackPastASaveNamesTheCopyThatKeepsIt() {
        let runtime = RewindRuntime()
        runtime.keptSave = "Main before rewinding"
        let (driver, refreshes) = makeDriver(runtime)
        let copies = Count()
        driver.onRewindKeptSave = { if $0 == "Main before rewinding" { copies.add() } }
        driver.setRewinding(true)
        driver.start()
        XCTAssertTrue(refreshes.send(until: { runtime.rewinds > 3 }))
        driver.stop()
        XCTAssertEqual(copies.value, 1)
    }

    func testARefusedRewindReportsOnceAndPlaysOnAfterLettingGo() {
        let runtime = RewindRuntime()
        runtime.refusesRewind = true
        let (driver, refreshes) = makeDriver(runtime)
        let errors = Count(), ticks = Count()
        driver.onRewindError = { _ in errors.add() }
        driver.setRewinding(true)
        driver.start()
        defer { driver.stop() }
        XCTAssertTrue(refreshes.send(until: { ticks.add(); return ticks.value > 10 && errors.value > 0 }))
        XCTAssertEqual(errors.value, 1)
        XCTAssertEqual(runtime.frames, 0)
        driver.setRewinding(false)
        XCTAssertTrue(refreshes.send(until: { runtime.frames > 0 }))
        XCTAssertEqual(runtime.calls, [], "a rewind that never began has nothing to end")
    }
}

@MainActor
final class RewindGameplayTests: XCTestCase {
    private func makeGameplay(
        ownsPlus: Bool = true, length: RewindLength = .oneMinute, tapGameForMenu: Bool = false, holdGameToRewind: Bool = false
    ) -> (GameplayViewController, RewindRuntime) {
        let runtime = RewindRuntime()
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, rewindLength: length, holdGameToRewind: holdGameToRewind,
            tapGameForMenu: tapGameForMenu, controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        gameplay.plus = .fixed(ownsPlus: ownsPlus)
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        gameplay.view.layoutIfNeeded()
        gameplay.view.layoutIfNeeded()
        return (gameplay, runtime)
    }

    private func wait(until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }

    func testThePausedRewindButtonRewindsAndLeavesTheGamePaused() throws {
        let (gameplay, runtime) = makeGameplay()
        XCTAssertNil(gameplay.holdRewindButton, "the button belongs to the paused screen")
        _ = gameplay.prepareGameMenu()
        let frames = runtime.frames
        let hold = try XCTUnwrap(gameplay.holdRewindButton)
        hold(true)
        XCTAssertTrue(wait(until: { runtime.rewinds > 2 && gameplay.rewindBadgeText != nil }))
        hold(false)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertNil(gameplay.rewindBadgeText)
        XCTAssertEqual(runtime.frames, frames)
        XCTAssertEqual(runtime.calls, ["begin", "end"])
    }

    func testTheLeftTriggerRewindsARunningGameWhichPlaysOn() {
        let (gameplay, runtime) = makeGameplay()
        gameplay.leftTriggerChanged(true)
        XCTAssertTrue(wait(until: { runtime.rewinds > 2 }))
        XCTAssertFalse(gameplay.isShowingPaused)
        gameplay.leftTriggerChanged(false)
        let frames = runtime.frames
        XCTAssertTrue(wait(until: { runtime.frames > frames }))
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertEqual(runtime.calls, ["begin", "end"])
    }

    func testLeavingTheAppEndsARewind() {
        let (gameplay, runtime) = makeGameplay()
        gameplay.leftTriggerChanged(true)
        XCTAssertTrue(wait(until: { runtime.rewinds > 0 }))
        gameplay.sceneWillDeactivate()
        XCTAssertFalse(gameplay.isRewinding)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertEqual(runtime.calls, ["begin", "end"])
        gameplay.leftTriggerChanged(true)
        XCTAssertFalse(gameplay.isRewinding, "nothing rewinds while the game can't be seen")
        gameplay.sceneDidActivate()
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testRewindOffOrWithoutPlusKeepsNothingAndTheTriggerResumes() {
        for (ownsPlus, length) in [(true, RewindLength.off), (false, .oneMinute)] {
            let (gameplay, runtime) = makeGameplay(ownsPlus: ownsPlus, length: length)
            XCTAssertEqual(runtime.lengths.last, 0)
            _ = gameplay.prepareGameMenu()
            XCTAssertNil(gameplay.holdRewindButton)
            gameplay.leftTriggerChanged(true)
            XCTAssertFalse(gameplay.isRewinding)
            XCTAssertTrue(gameplay.isRunningFrames)
        }
    }

    func testAChangedLengthReachesTheOpenGame() {
        let (gameplay, runtime) = makeGameplay()
        XCTAssertEqual(runtime.lengths, [60])
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off, frameBlending: .off, rewindLength: .fiveMinutes
        )
        XCTAssertEqual(runtime.lengths, [60, 300])
    }

    func testHoldingThePictureRewindsOnlyWhenTurnedOnAndTheMenuDoesNotHaveIt() {
        let off = makeGameplay().0
        let center = CGPoint(x: off.gamePictureFrame.midX, y: off.gamePictureFrame.midY)
        XCTAssertFalse(off.holdRewinds(at: center))
        XCTAssertTrue(makeGameplay(holdGameToRewind: true).0.holdRewinds(at: center))
        XCTAssertFalse(makeGameplay(tapGameForMenu: true, holdGameToRewind: true).0.holdRewinds(at: center))
        XCTAssertFalse(makeGameplay(ownsPlus: false, holdGameToRewind: true).0.holdRewinds(at: center))
        XCTAssertFalse(makeGameplay(holdGameToRewind: true).0.holdRewinds(at: CGPoint(x: center.x, y: 840)))
    }

    func testTheBadgeSaysHowFarBackAndHowMuchIsLeft() {
        XCTAssertEqual(
            RewindBadge.text(RewindProgress(frame: nil, rewoundNanoseconds: 12_400_000_000, remainingNanoseconds: 78_000_000_000)),
            "−0:12 · 1:18 left"
        )
    }

    func testATapOnRewindSaysToHoldIt() throws {
        let (gameplay, _) = makeGameplay()
        gameplay.showRewindHint()
        XCTAssertNil(gameplay.rewindBadgeText, "there is no Rewind button while the game runs")
        _ = gameplay.prepareGameMenu()
        gameplay.showRewindHint()
        XCTAssertEqual(gameplay.rewindBadgeText, "Hold to rewind")
        let hold = try XCTUnwrap(gameplay.holdRewindButton)
        hold(true)
        XCTAssertTrue(wait(until: { gameplay.rewindBadgeText?.contains("left") == true }))
        hold(false)
        XCTAssertNil(gameplay.rewindBadgeText)

        let button = RewindButton(frame: .zero)
        var taps = 0
        button.onTapped = { taps += 1 }
        button.sendActions(for: .touchDown)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(taps, 1)
        button.sendActions(for: .touchDown)
        Thread.sleep(forTimeInterval: RewindButton.tapSeconds + 0.1)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(taps, 1, "a hold rewound, so it needs no hint")
    }

    func testWithoutPlusSpeedListsEachPlusFeatureOnce() throws {
        func rows(_ gameplay: GameplayViewController) throws -> [[String]] {
            try speedMenu(gameplay).children.compactMap { ($0 as? UIMenu)?.children.map(\.title) }
        }
        XCTAssertEqual(
            try rows(makeGameplay(ownsPlus: false).0), [["Normal", "Fast Forward (2×)"], ["Slow Motion (Plus)", "Rewind (Plus)"]]
        )
        XCTAssertEqual(try rows(makeGameplay().0).count, 1, "with Plus, Rewind is on the paused game")
    }

    private func speedMenu(_ gameplay: GameplayViewController) throws -> UIMenu {
        try XCTUnwrap(gameplay.prepareGameMenu().compactMap { $0 as? UIMenu }.first { $0.title == "Speed" })
    }

    private func speeds(_ gameplay: GameplayViewController) throws -> [UIAction] {
        try XCTUnwrap(speedMenu(gameplay).children.first as? UIMenu).children.compactMap { $0 as? UIAction }
    }

    func testTheLogoShowsTheSlowSpeed() throws {
        let gameplay = makeGameplay().0
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        gameplay.chooseSlowMotion(.half)
        XCTAssertEqual(logo.activity?.kind, .slowMotion)
        XCTAssertEqual(logo.activity?.shortText, "0.5×")
        gameplay.returnToNormalSpeed()
        XCTAssertNil(logo.activity)
    }

    func testVoiceOverHearsHowFarTheGameWentBack() {
        func said(_ rewound: UInt64, _ remaining: UInt64) -> String {
            RewindBadge.announcement(RewindProgress(
                frame: nil, rewoundNanoseconds: rewound * 1_000_000_000, remainingNanoseconds: remaining * 1_000_000_000
            ))
        }
        XCTAssertEqual(said(2, 28), "Went back 2 seconds. 28 seconds left.")
        XCTAssertEqual(said(5, 0), "Went back 5 seconds. That’s as far as Rewind goes.")
    }

    func testRewindStaysOnTheNarrowestScreenAtTheLargestTextSize() throws {
        let gameplay = makeGameplay().0
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 693))
        window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.rootViewController = gameplay
        window.isHidden = false
        defer { window.isHidden = true }
        _ = gameplay.prepareGameMenu()
        window.layoutIfNeeded()
        let button = try XCTUnwrap(gameplay.view.subviews.flatMap { $0.subviews }.compactMap { $0 as? RewindButton }.first)
        XCTAssertFalse(button.isHidden)
        let controls = try XCTUnwrap(button.superview)
        XCTAssertGreaterThan(button.frame.width, 0)
        XCTAssertGreaterThanOrEqual(controls.frame.minX, 0)
        XCTAssertLessThanOrEqual(controls.frame.maxX, 320, "Resume, beside it, stays on the screen too")
    }

    func testAChosenSlowSpeedStaysUntilNormalOrFastForward() throws {
        let (gameplay, runtime) = makeGameplay()
        gameplay.chooseSlowMotion(.half)
        XCTAssertTrue(wait(until: { runtime.speeds.last == .multiplier(0.5) }))
        gameplay.chooseSlowMotion(.quarter)
        XCTAssertEqual(gameplay.slowMotionSpeed, .quarter)
        gameplay.chooseSlowMotion(.quarter)
        XCTAssertEqual(gameplay.slowMotionSpeed, .quarter)
        gameplay.returnToNormalSpeed()
        XCTAssertNil(gameplay.slowMotionSpeed)
        XCTAssertTrue(wait(until: { runtime.speeds.last == .normal }))

        gameplay.chooseSlowMotion(.threeQuarters)
        let row = try XCTUnwrap(gameplay.prepareGameMenu().first as? UIMenu)
        let fastForward = try XCTUnwrap(row.children.compactMap { $0 as? UIAction }.first { $0.title == "2× Speed" })
        let button = UIButton(type: .system)
        button.addAction(fastForward, for: .touchUpInside)
        button.sendActions(for: .touchUpInside)
        XCTAssertNil(gameplay.slowMotionSpeed)
        XCTAssertTrue(wait(until: { runtime.speeds.last == .multiplier(2) }))
        gameplay.chooseSlowMotion(.half)
        XCTAssertTrue(wait(until: { runtime.speeds.last == .multiplier(0.5) }))
    }

    func testSpeedListsEverySpeedAndChecksTheOneInUse() throws {
        let (gameplay, _) = makeGameplay()
        XCTAssertNil(try speedMenu(gameplay).subtitle)
        XCTAssertEqual(try speeds(gameplay).map(\.title), ["0.25×", "0.5×", "0.75×", "Normal", "Fast Forward (2×)"])
        XCTAssertEqual(try speeds(gameplay).map(\.state), [.off, .off, .off, .on, .off])
        gameplay.chooseSlowMotion(.half)
        XCTAssertEqual(try speedMenu(gameplay).subtitle, "0.5×")
        XCTAssertEqual(try speeds(gameplay).map(\.state), [.off, .on, .off, .off, .off])

        let (locked, runtime) = makeGameplay(ownsPlus: false)
        locked.chooseSlowMotion(.half)
        XCTAssertNil(locked.slowMotionSpeed)
        XCTAssertEqual(runtime.speeds, [])
    }

    func testChoosingASpeedPlaysOnAndNormalEndsFastForward() throws {
        let (gameplay, runtime) = makeGameplay()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        func choose(_ title: String) throws {
            let button = UIButton(type: .system)
            button.addAction(try XCTUnwrap(speeds(gameplay).first { $0.title == title }), for: .touchUpInside)
            button.sendActions(for: .touchUpInside)
        }
        try choose("Fast Forward (2×)")
        XCTAssertTrue(wait(until: { runtime.speeds.last == .multiplier(2) }))
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertEqual(logo.activity?.kind, .fastForward)
        XCTAssertEqual(logo.activity?.shortText, "2×")
        XCTAssertEqual(try speedMenu(gameplay).subtitle, "2×")
        XCTAssertEqual(try speeds(gameplay).map(\.state), [.off, .off, .off, .off, .on])
        try choose("Fast Forward (2×)")
        XCTAssertEqual(try speedMenu(gameplay).subtitle, "2×", "choosing the speed in use keeps it")
        try choose("Normal")
        XCTAssertTrue(wait(until: { runtime.speeds.last == .normal }))
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertNil(logo.activity)
        XCTAssertEqual(try speeds(gameplay).map(\.state), [.off, .off, .off, .on, .off])
    }
}

private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}

/// Sends refreshes only when a test asks for them.
private final class Refreshes: DisplayRefreshSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: DisplayRefreshHandler?

    func attach(_ handler: @escaping DisplayRefreshHandler) -> any DisplayRefreshSource {
        lock.withLock { self.handler = handler }
        return self
    }

    func start() {}
    func cancel() { lock.withLock { handler = nil } }

    func send(until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline {
            lock.withLock { handler?(16_742_706, 16_742_706) }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return condition()
    }
}

/// Counts what the game was asked to do, and always has more to rewind.
final class RewindRuntime: GameplayRuntime, @unchecked Sendable {
    struct Refused: Error {}
    private let lock = NSLock()
    private var frameCount = 0
    private var rewindCount = 0
    private var log: [String] = []
    private var speedLog: [EmulationSpeed] = []
    private var lengthLog: [Int] = []
    var refusesRewind = false
    var keptSave: String?

    var frames: Int { lock.withLock { frameCount } }
    var rewinds: Int { lock.withLock { rewindCount } }
    var calls: [String] { lock.withLock { log } }
    var speeds: [EmulationSpeed] { lock.withLock { speedLog } }
    var lengths: [Int] { lock.withLock { lengthLog } }
    var currentFrame: EmulatorVideoFrame? { nil }
    var playtimeSeconds: Double { 0 }

    private static let picture = EmulatorVideoFrame(
        width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 16_742_706
    )

    func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        lock.withLock { frameCount += 1 }
        return Self.picture
    }

    func drainAudio(maxFrames: Int) throws -> [StereoSample] { [StereoSample(left: 1, right: 1)] }
    func serializedState() throws -> Data { Data() }
    func setSpeed(_ speed: EmulationSpeed) throws { lock.withLock { speedLog.append(speed) } }
    func setButtonBounce(_ enabled: Bool) throws {}
    func setSuperGameBoyBorder(_ enabled: Bool) throws {}
    func setAudioFilter(_ filter: AudioFilter) throws {}
    func setDisplaySettings(
        colorCorrection: ColorCorrection, dmgPalette: ScreenPalette, advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? { nil }
    func consumeRumbleAmplitude() throws -> Double { 0 }
    func setRewindLength(seconds: Int) throws { lock.withLock { lengthLog.append(seconds) } }
    func beginRewind() throws {
        if refusesRewind { throw Refused() }
        lock.withLock { log.append("begin") }
    }
    func endRewind() throws -> String? {
        lock.withLock { log.append("end") }
        return keptSave
    }
    func rewind(by nanoseconds: UInt64) throws -> RewindProgress {
        let count = lock.withLock { () -> Int in
            rewindCount += 1
            return rewindCount
        }
        return RewindProgress(frame: Self.picture, rewoundNanoseconds: UInt64(count) * 66_000_000, remainingNanoseconds: 5_000_000_000)
    }
    func pause() throws {}
    func resume() throws {}
    func background() throws {}
    func foreground(policy: AutoResumePolicy) throws -> Bool { true }
    func stop(createAutoState: Bool) throws {}
    func stop(createAutoState: Bool, discardUnsaved: Bool) throws {}
    func flushBatteryIfChanged() throws -> Bool { false }
    func restart() throws {}
}
