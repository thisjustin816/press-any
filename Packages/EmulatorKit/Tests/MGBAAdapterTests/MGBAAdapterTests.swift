import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import MGBAAdapter
import XCTest

/// Runs `TestROMs/src/gba-buttons`, which lights an indicator for each held button, plays a tone on
/// the left for L, on the right for R and on both for A, and saves a counter that goes up at each
/// boot and each A press.
final class MGBAAdapterTests: XCTestCase {
    private static let navy = Pixel(red: 0x18, green: 0x18, blue: 0x63)
    private static let gray = Pixel(red: 0x63, green: 0x63, blue: 0x63)
    private static let green = Pixel(red: 0x21, green: 0xBD, blue: 0x39)
    /// Enough for the game to draw its screen and count its boot.
    private static let bootFrames = 30
    private static let leftShoulder = (x: 10, y: 7)
    private static let rightShoulder = (x: 206, y: 7)

    func testTheFactoryRunsOnlyGameBoyAdvanceGames() throws {
        let factory = MGBACoreFactory()
        XCTAssertEqual(factory.supportedSystems, [.gameBoyAdvance])
        let core = try factory.makeCore()
        XCTAssertEqual(core.descriptor, factory.descriptor)
        XCTAssertThrowsError(try core.loadImage(rom(), system: .gameBoyColor)) {
            XCTAssertEqual($0 as? MGBAAdapterError, .unsupportedSystem(.gameBoyColor))
        }
    }

    func testDrawsTheGameAtTheConsolesSizeAndSpeed() throws {
        let core = try makeCore()
        let frame = try run(core, frames: 1)
        XCTAssertEqual(frame.width, 240)
        XCTAssertEqual(frame.height, 160)
        XCTAssertEqual(frame.bgra8888.count, 240 * 160 * 4)
        XCTAssertEqual(pixel(frame, (x: 2, y: 2)), Self.navy)
        XCTAssertEqual(pixel(frame, Self.leftShoulder), Self.gray)
        // 280,896 cycles at 16.78 MHz, about 59.73 frames a second.
        XCTAssertEqual(Double(frame.emulatedNanoseconds), 16_742_706, accuracy: 2_000)
    }

    func testEachShoulderButtonReachesTheGame() throws {
        let core = try makeCore()
        var frame = try run(core, frames: 3, input: .init(l: true))
        XCTAssertEqual(pixel(frame, Self.leftShoulder), Self.green)
        XCTAssertEqual(pixel(frame, Self.rightShoulder), Self.gray)
        frame = try run(core, frames: 3, input: .init(r: true))
        XCTAssertEqual(pixel(frame, Self.leftShoulder), Self.gray)
        XCTAssertEqual(pixel(frame, Self.rightShoulder), Self.green)
    }

    func testEveryOtherButtonLightsItsOwnIndicator() throws {
        let buttons: [(EmulatorInputState, (x: Int, y: Int))] = [
            (.init(up: true), (34, 59)), (.init(left: true), (10, 81)),
            (.init(right: true), (58, 81)), (.init(down: true), (34, 103)),
            (.init(b: true), (174, 87)), (.init(a: true), (206, 73)),
            (.init(select: true), (90, 111)), (.init(start: true), (126, 111)),
        ]
        let core = try makeCore()
        for (index, button) in buttons.enumerated() {
            let frame = try run(core, frames: 3, input: button.0)
            for (other, expected) in buttons.enumerated() {
                XCTAssertEqual(pixel(frame, expected.1), other == index ? Self.green : Self.gray, "\(index), \(other)")
            }
        }
    }

    func testSoundPlaysOnTheSideTheGameAsksFor() throws {
        let silent = try sound(holding: .init())
        XCTAssertEqual(silent.left, 0)
        XCTAssertEqual(silent.right, 0)
        // A second of emulated time makes a second of samples.
        XCTAssertEqual(Double(silent.count), 48_000, accuracy: 300)

        let left = try sound(holding: .init(l: true))
        XCTAssertGreaterThan(left.left, 1_000)
        XCTAssertEqual(left.right, 0)
        XCTAssertEqual(left.leftCrossings, 880, accuracy: 20) // 440 Hz

        let right = try sound(holding: .init(r: true))
        XCTAssertEqual(right.left, 0)
        XCTAssertGreaterThan(right.right, 1_000)
        XCTAssertEqual(right.rightCrossings, 1_760, accuracy: 40) // 880 Hz

        let sampled = try sound(holding: .init(a: true))
        XCTAssertGreaterThan(sampled.left, 1_000)
        XCTAssertEqual(sampled.left, sampled.right)
        XCTAssertEqual(sampled.leftCrossings, 1_024, accuracy: 60) // 512 Hz
    }

    func testASaveCarriesToANewCore() throws {
        let first = try makeCore()
        try run(first, frames: 3, input: .init(a: true))
        let save = try first.persistentSaveData()
        XCTAssertEqual(save.count, 32_768)
        XCTAssertEqual(counter(save), 2)

        let second = MGBAAdapter()
        try second.loadImage(rom(), system: .gameBoyAdvance)
        try second.loadPersistentSave(save)
        try run(second, frames: Self.bootFrames)
        XCTAssertEqual(counter(try second.persistentSaveData()), 3)
    }

    func testResetKeepsTheSave() throws {
        let core = try makeCore()
        try core.reset()
        try run(core, frames: Self.bootFrames)
        XCTAssertEqual(counter(try core.persistentSaveData()), 2)
    }

    func testAStateRestoresThePictureTheSaveAndWhatFollows() throws {
        let core = try makeCore()
        let state = try core.serializeState()
        let next = try run(core, frames: 5)
        let savedAtState = try core.persistentSaveData()
        try run(core, frames: 3, input: .init(a: true))
        XCTAssertNotEqual(try core.persistentSaveData(), savedAtState)

        try core.deserializeState(state)
        XCTAssertEqual(try core.persistentSaveData(), savedAtState)
        XCTAssertEqual(try run(core, frames: 5).bgra8888, next.bgra8888)

        let other = try makeCore()
        try other.deserializeState(state)
        XCTAssertEqual(try other.persistentSaveData(), savedAtState)
        XCTAssertEqual(try run(other, frames: 5).bgra8888, next.bgra8888)
    }

    func testARecordingReplaysFromAnyChunksStateWithItsButtons() throws {
        let core = try makeCore()
        while !core.drainAudio(maxFrames: 4_096).isEmpty {}
        let inputs: [EmulatorInputState] = [.init(l: true), .init(), .init(r: true), .init(a: true), .init(up: true, l: true, r: true)]
        let recorder = GameplayRecorder(
            header: GameplayRecordingHeader(sampleRate: 48_000), buttons: .gameBoyAdvance, recentNanoseconds: 0
        )
        var file = try recorder.start(includingRecent: false)
        var played: [EmulatorInputState] = []
        for n in 0..<90 {
            let input = inputs[n / 7 % inputs.count]
            let state = n % 30 == 0 ? try core.serializeState() : nil
            let video = try core.runFrame(input: input)
            let samples = core.drainAudio(maxFrames: 4_096)
            file.append(try recorder.append(RecordedFrame(video: video, input: input, samples: samples, state: state)))
            played.append(input)
        }
        file.append(try recorder.stop())

        let reader = try GameplayRecordingReader(data: file)
        XCTAssertEqual(reader.chunks.map(\.frameCount), [30, 30, 30])
        XCTAssertEqual(try reader.chunks.flatMap { try reader.frames(in: $0) }.map(\.input), played)
        for chunk in reader.chunks {
            XCTAssertEqual(chunk.width, 240)
            XCTAssertEqual(chunk.height, 160)
            let frames = try reader.frames(in: chunk)
            let replay = try makeCore()
            try replay.deserializeState(XCTUnwrap(frames.first?.state))
            let matches = try frames.map { try replay.runFrame(input: $0.input).bgra8888 == $0.video.bgra8888 }
            XCTAssertFalse(matches.contains(false), "chunk \(chunk.index)")
        }
    }

    func testAGameWithNoSaveMemoryLoadsItsState() throws {
        // The tilt ROM, without the game code that turns a save on.
        var rom = try TestROMFixtures.rom("gba-tilt.gba")
        rom.replaceSubrange(0xac..<0xb0, with: Data("ZPAE".utf8))
        let core = MGBAAdapter()
        try core.loadImage(rom, system: .gameBoyAdvance)
        _ = try run(core, frames: 5)
        XCTAssertTrue(try core.persistentSaveData().isEmpty)
        let state = try core.serializeState()
        let expected = try run(core, frames: 20)
        try core.deserializeState(state)
        XCTAssertEqual(try run(core, frames: 20).bgra8888, expected.bgra8888)
    }

    func testAStateLoadsWhateverTheConsoleIsDoingWhenItsFrameEnds() throws {
        // Start copies over and over, so that some frames end partway through starting one.
        let program: [UInt32] = [
            0xe3a0_0301, 0xe280_00b0, // r0 = the first copy register
            0xe3a0_1402, 0xe281_2802, 0xe3a0_3321, 0xe283_3004, // four words, right away
            0xe3a0_4000, 0xe3a0_5000, 0xe3a0_6000, 0xe3a0_7000, 0xe3a0_8000, 0xe3a0_9000,
            0xe1a0_a001, 0xe281_b801, 0xe3a0_c496, 0xe28c_c001, // one word as each picture ends
            0xe880_1ffe, 0xeaff_fffd, // write every copy register, and again
        ]
        var rom = try rom()
        let entry = 0xc0, branch = UInt32(0xea00_0000 | (entry / 4 - 2))
        rom.replaceSubrange(0..<4, with: withUnsafeBytes(of: branch.littleEndian) { Data($0) })
        let code = program.map(\.littleEndian).withUnsafeBytes { Data($0) }
        rom.replaceSubrange(entry..<entry + code.count, with: code)
        let core = MGBAAdapter(), other = MGBAAdapter()
        try core.loadImage(rom, system: .gameBoyAdvance)
        try other.loadImage(rom, system: .gameBoyAdvance)
        for frame in 1...40 {
            _ = try run(core, frames: 1)
            XCTAssertNoThrow(try other.deserializeState(core.serializeState()), "frame \(frame)")
        }
    }

    func testADamagedStateIsRefusedAndLeavesTheGameRunning() throws {
        let core = try makeCore()
        let state = try core.serializeState()
        let save = try core.persistentSaveData()
        let expected = try run(core, frames: 5)
        try core.deserializeState(state)

        for damaged in [Data(), Data(count: state.count), state.prefix(1_000), state.dropLast(20_000)] {
            XCTAssertThrowsError(try core.deserializeState(Data(damaged)), "\(damaged.count)") {
                XCTAssertEqual($0 as? MGBAAdapterError, .stateLoadFailed)
            }
        }
        XCTAssertEqual(try core.persistentSaveData(), save)
        XCTAssertEqual(try run(core, frames: 5).bgra8888, expected.bgra8888)
    }

    func testAnImageThatIsNotAGameIsRefused() throws {
        let core = MGBAAdapter()
        for image in try [Data(), Data(count: 100), Data(count: 32_768), TestROMFixtures.rom("gbdk450-gbc.gbc")] {
            XCTAssertThrowsError(try core.loadImage(image, system: .gameBoyAdvance)) {
                XCTAssertEqual($0 as? MGBAAdapterError, .romLoadFailed)
            }
        }
        XCTAssertThrowsError(try core.runFrame(input: .init())) {
            XCTAssertEqual($0 as? MGBAAdapterError, .romNotLoaded)
        }
    }

    // MARK: -

    private struct Pixel: Equatable {
        let red, green, blue: UInt8
    }

    private struct Sound {
        var count = 0, left = 0, right = 0, leftCrossings = 0, rightCrossings = 0
    }

    private func rom() throws -> Data { try TestROMFixtures.rom("gba-buttons.gba") }

    private func makeCore() throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(rom(), system: .gameBoyAdvance)
        try run(core, frames: Self.bootFrames)
        return core
    }

    @discardableResult
    private func run(_ core: MGBAAdapter, frames: Int, input: EmulatorInputState = .init()) throws -> EmulatorVideoFrame {
        var last: EmulatorVideoFrame?
        for _ in 0..<frames { last = try core.runFrame(input: input) }
        return try XCTUnwrap(last)
    }

    private func pixel(_ frame: EmulatorVideoFrame, _ point: (x: Int, y: Int)) -> Pixel {
        let offset = (point.y * frame.width + point.x) * 4
        XCTAssertEqual(frame.bgra8888[offset + 3], 0xFF)
        return Pixel(red: frame.bgra8888[offset + 2], green: frame.bgra8888[offset + 1], blue: frame.bgra8888[offset])
    }

    /// The loudest sample on each side over a second, once the button has been held a while, and how
    /// often each side passes the middle of its range.
    private func sound(holding input: EmulatorInputState) throws -> Sound {
        let core = try makeCore()
        try run(core, frames: 10, input: input)
        while !core.drainAudio(maxFrames: 4_096).isEmpty {}
        var samples: [StereoSample] = []
        for _ in 0..<60 {
            try run(core, frames: 1, input: input)
            samples += core.drainAudio(maxFrames: 4_096)
        }
        func crossings(_ side: KeyPath<StereoSample, Int16>) -> Int {
            let values = samples.map { Int($0[keyPath: side]) }
            let middle = ((values.max() ?? 0) + (values.min() ?? 0)) / 2
            return zip(values, values.dropFirst()).count { ($0 < middle) != ($1 < middle) }
        }
        return Sound(
            count: samples.count,
            left: samples.map { abs(Int($0.left)) }.max() ?? 0,
            right: samples.map { abs(Int($0.right)) }.max() ?? 0,
            leftCrossings: crossings(\.left), rightCrossings: crossings(\.right)
        )
    }

    private func counter(_ save: Data) -> Int? {
        guard save.count >= 4, save[0] == UInt8(ascii: "P"), save[1] == UInt8(ascii: "A") else { return nil }
        return Int(save[2]) | Int(save[3]) << 8
    }
}
