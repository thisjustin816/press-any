import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import SameBoyAdapter
import XCTest

final class SameBoyKnockTests: XCTestCase {
    private static let answer = KnockAnswer(name: "PRESS ANY", version: "2.0.1")
    private static let silence = [UInt8](repeating: 0xff, count: 16)
    private static let models: [HardwareModel] = [
        .gameBoy, .gameBoyPocket, .superGameBoy, .superGameBoy2, .gameBoyColor, .gameBoyAdvance, .gameBoyPlayer,
    ]

    override func setUpWithError() throws {
        try SameBoyAdapterTests.requireGeneratedBootROMs()
    }

    func testTheTestROMReadsTheAnswerOnlyAfterKnockingOnEveryModel() throws {
        let expected = Array("PRESS ANY".utf8) + [1, 2, 0, 1, 0xff, 0xff, 0xff]
        for model in Self.models {
            let core = try makeCore(TestROMFixtures.rom("knock.gbc"), model: model)
            try run(core, frames: 10)
            XCTAssertEqual(read(core, 0xde00, 16), Self.silence, "\(model) before the knock")
            XCTAssertEqual(read(core, 0xde10, 16), expected, "\(model)")
        }
    }

    func testAKnockWithNoAnswerSetReadsLikeAConsole() throws {
        for model in Self.models {
            let core = try makeCore(TestROMFixtures.rom("knock.gbc"), model: model, answer: nil)
            try run(core, frames: 10)
            XCTAssertEqual(read(core, 0xde00, 32), Self.silence + Self.silence, "\(model)")
        }
    }

    func testAGameThatNeverKnocksRunsTheSame() throws {
        for rom in ["gbdk450-dual.gbc", "gbstudio-gbc.gbc"] {
            // Work RAM holds noise at power-on, so both start from one console's state.
            let start = try makeCore(TestROMFixtures.rom(rom)).serializeState()
            let states = try [Self.answer, nil].map { answer in
                let core = try makeCore(TestROMFixtures.rom(rom), answer: answer)
                try core.deserializeState(start)
                for frame in 0..<180 { _ = try core.runFrame(input: .init(right: frame % 40 < 20, a: frame % 60 < 5)) }
                return try core.serializeState()
            }
            XCTAssertEqual(states[0], states[1], rom)
        }
    }

    func testOnlyTheWholeKnockIsAnswered() throws {
        let cases: [(String, [Step], [UInt8])] = [
            ("cut short", [.write("KNOC"), .read(2)], [0xff, 0xff]),
            ("one wrong byte", [.write("KNICK"), .read(2)], [0xff, 0xff]),
            ("a false start", [.write("KNKNOCK"), .read(2)], [0x50, 0x52]),
            ("a repeated first byte", [.write("KKNOCK"), .read(2)], [0x50, 0x52]),
            ("read in the middle", [.write("KNO"), .read(1), .write("CK"), .read(2)], [0xff, 0xff, 0xff]),
            ("written to in the middle of the answer", [.write("KNOCK"), .read(2), .write("X"), .read(2)], [0x50, 0x52, 0xff, 0xff]),
            ("knocked again in the middle of the answer", [.write("KNOCK"), .read(2), .write("KNOCK"), .read(2)], [0x50, 0x52, 0x50, 0x52]),
            ("read past the end", [.write("KNOCK"), .read(15)], Self.answer.bytes + [0xff, 0xff]),
        ]
        for (name, steps, expected) in cases {
            let core = try makeCore(rom(steps))
            try run(core, frames: 10)
            XCTAssertEqual(read(core, 0xc000, expected.count), expected, name)
        }
    }

    func testTheTestROMGivesItsColorsOnEveryModel() throws {
        for model in Self.models {
            let core = try makeCore(TestROMFixtures.rom("knock.gbc"), model: model)
            XCTAssertNil(core.controllerColors, "\(model) before the game runs")
            try run(core, frames: 10)
            XCTAssertEqual(core.controllerColors, ControllerColors(bytes: [46, 160, 120, 70, 60, 130]), "\(model)")
        }
        let unanswered = try makeCore(TestROMFixtures.rom("knock.gbc"), answer: nil)
        try run(unanswered, frames: 10)
        XCTAssertNil(unanswered.controllerColors)
    }

    func testOnlyAWholeColorMessageSetsColors() throws {
        // The colors hold the first letters of both words, which mean nothing there.
        let colors: [UInt8] = [0x43, 0x4b, 0xff, 0, 0x4b, 0x43], other: [UInt8] = [1, 2, 3, 4, 5, 6]
        let cases: [(String, [Step], [UInt8]?)] = [
            ("whole", [.write("COLOR"), .send(colors)], colors),
            ("without knocking first, twice", [.write("COLOR"), .send(colors), .write("COLOR"), .send(other)], other),
            ("cut short", [.write("COLOR"), .send(Array(colors.dropLast()))], nil),
            ("cut short after a whole one", [.write("COLOR"), .send(colors), .write("COLOR"), .send([1])], colors),
            ("a wrong letter", [.write("COLOUR"), .send(colors)], nil),
            ("a false start", [.write("COCOLOR"), .send(colors)], colors),
            ("read in the middle", [.write("COL"), .read(1), .write("OR"), .send(colors)], colors),
            ("after part of a knock", [.write("KNCOLOR"), .send(colors)], colors),
            ("in the middle of the answer", [.write("KNOCK"), .read(2), .write("COLOR"), .send(colors)], colors),
        ]
        for (name, steps, expected) in cases {
            let core = try makeCore(rom(steps))
            try run(core, frames: 10)
            XCTAssertEqual(core.controllerColors?.bytes, expected, name)
        }
    }

    func testKnocksAndColorsDontMixUp() throws {
        let colors: [UInt8] = [0x4b, 0x4e, 0x4f, 0x43, 0x4b, 0]
        for (name, steps, answer) in [
            ("colors that spell a knock", [.write("COLOR"), .send(colors), .read(2)], [0xff, 0xff]),
            ("a knock after colors", [.write("COLOR"), .send(colors), .write("KNOCK"), .read(2)], [0x50, 0x52]),
            ("a knock after part of a color message", [.write("COLKNOCK"), .read(2)], [0x50, 0x52]),
            ("an answer cut off by colors", [.write("KNOCK"), .read(1), .write("C"), .read(1)], [0x50, 0xff]),
        ] as [(String, [Step], [UInt8])] {
            let core = try makeCore(rom(steps))
            try run(core, frames: 10)
            XCTAssertEqual(read(core, 0xc000, 2), answer, name)
        }
    }

    func testAColorMessageSurvivesRedrawingAndLinkReplaysButNotAState() throws {
        let colors: [UInt8] = [1, 2, 3, 4, 5, 6]
        let steps: [Step] = [.write("COLOR"), .send([1, 2, 3]), .wait, .send([4, 5, 6])]
        for (name, action, expected) in [
            ("redrawing", { _ = try $0.pictureOfLoadedState() }, colors),
            ("a state", { try $0.deserializeState($0.serializeState()) }, nil),
        ] as [(String, (SameBoyAdapter) throws -> Void, [UInt8]?)] {
            let core = try makeCore(rom(steps))
            try run(core, frames: 10)
            XCTAssertNil(core.controllerColors, "\(name): stopped in the middle")
            try action(core)
            try run(core, frames: 60)
            XCTAssertEqual(core.controllerColors?.bytes, expected, name)
        }

        let linked = try makeCore(rom(steps + [.wait, .write("COLOR"), .send([9, 9, 9])]))
        try linked.connectRemoteCable(player: 0, port: SilentPort())
        try run(linked, frames: 10)
        let snapshot = try linked.takeLinkSnapshot(reusing: nil)
        try run(linked, frames: 120)
        try linked.restoreLinkSnapshot(snapshot)
        try run(linked, frames: 25)
        XCTAssertEqual(linked.controllerColors?.bytes, colors, "a replay goes on from the snapshot's place in the message")
    }

    func testAResetAndALoadedStateKeepTheColors() throws {
        let core = try makeCore(TestROMFixtures.rom("knock.gbc"))
        try run(core, frames: 10)
        let colors = try XCTUnwrap(core.controllerColors)
        try core.deserializeState(core.serializeState())
        XCTAssertEqual(core.controllerColors, colors)
        try core.reset()
        XCTAssertEqual(core.controllerColors, colors)
    }

    /// The program stops for half a second after two bytes, and something happens to the console.
    func testRedrawingAndLinkReplaysKeepTheExchangeWhileAStateOrAResetEndsIt() throws {
        let steps: [Step] = [.write("KNOCK"), .read(2), .wait, .read(2)]
        let cases: [(String, (SameBoyAdapter) throws -> Void, [UInt8])] = [
            ("nothing", { _ in }, [0x50, 0x52, 0x45, 0x53]),
            ("redrawing", { _ = try $0.pictureOfLoadedState() }, [0x50, 0x52, 0x45, 0x53]),
            ("a state", { try $0.deserializeState($0.serializeState()) }, [0x50, 0x52, 0xff, 0xff]),
        ]
        for (name, action, expected) in cases {
            let core = try makeCore(rom(steps))
            try run(core, frames: 10)
            XCTAssertEqual(read(core, 0xc000, 3), [0x50, 0x52, 0], "\(name): stopped in the middle")
            try action(core)
            try run(core, frames: 60)
            XCTAssertEqual(read(core, 0xc000, 4), expected, name)
        }

        let linked = try makeCore(rom(steps))
        let port = SilentPort()
        try linked.connectRemoteCable(player: 0, port: port)
        try run(linked, frames: 10)
        let snapshot = try linked.takeLinkSnapshot(reusing: nil)
        for _ in 0..<2 {
            try run(linked, frames: 60)
            XCTAssertEqual(read(linked, 0xc000, 4), [0x50, 0x52, 0x45, 0x53], "a replay reads the same bytes")
            try linked.restoreLinkSnapshot(snapshot)
        }

        let resetCore = try makeCore(rom([.read(2), .write("KNOCK"), .read(2)]))
        for _ in 0..<2 {
            try run(resetCore, frames: 10)
            XCTAssertEqual(read(resetCore, 0xc000, 4), [0xff, 0xff, 0x50, 0x52], "a reset ends the exchange")
            try resetCore.reset()
            try resetCore.skipBootAnimation()
        }
    }

    func testChangingTheModelKeepsAnswering() throws {
        let core = try makeCore(TestROMFixtures.rom("knock.gbc"), model: .gameBoyColor)
        try core.setHardwareModel(.gameBoy)
        try core.skipBootAnimation()
        try run(core, frames: 10)
        XCTAssertEqual(read(core, 0xde10, 9), Array("PRESS ANY".utf8))
    }

    func testTheVersionAlwaysTakesThreeBytesThatDifferFromAnUnansweredRead() {
        for (version, bytes) in [
            ("2.0.1", [2, 0, 1]), ("3", [3, 0, 0]), ("1.300.255", [1, 254, 254]), ("", [0, 0, 0]), ("4.5.6.7", [4, 5, 6]),
            ("2.-1.x", [2, 0, 0]),
        ] as [(String, [UInt8])] {
            XCTAssertEqual(KnockAnswer(name: "A", version: version).bytes, [0x41, 1] + bytes, version)
        }
    }

    private enum Step {
        /// Writes each character to 0xFF64.
        case write(String)
        case send([UInt8])
        /// Reads 0xFF64 this many times into the next bytes from 0xC000.
        case read(Int)
        /// Lets 30 frames go by.
        case wait
    }

    private static func sending(_ bytes: [UInt8]) -> [UInt8] {
        bytes.flatMap { [0x3e, $0, 0xe0, 0x64] } // ld a, n; ldh [$64], a
    }

    private func rom(_ steps: [Step]) -> Data {
        let body = steps.flatMap { step -> [UInt8] in
            switch step {
            case .write(let text): Self.sending(Array(text.utf8))
            case .send(let bytes): Self.sending(bytes)
            case .read(let count): (0..<count).flatMap { _ in [0xf0, 0x64, 0x22] } // ldh a, [$64]; ld [hl+], a
            case .wait: [
                0x06, 30,                       // ld b, 30
                0x76, 0x00,                     // .frame halt
                0xaf, 0xe0, 0x0f,               // xor a; ldh [rIF], a
                0x05, 0x20, 0xf8,               // dec b; jr nz, .frame
            ]
            }
        }
        let start: [UInt8] = [
            0xf3,                               // di
            0x3e, 0x01, 0xe0, 0xff,             // ld a, 1; ldh [rIE], a, so VBlank ends a halt
            0xaf, 0xe0, 0x0f, 0x47, 0x4f,       // xor a; ldh [rIF], a; ld b, a; ld c, a
            0x21, 0x00, 0xc0,                   // ld hl, $C000
            0x22, 0x22, 0x22, 0x22,             // clears the first four bytes
            0x2e, 0x00,                         // ld l, 0
        ]
        return TestROM.make(title: "KNOCKS", program: start + body + [0x18, 0xfe])
    }

    private final class SilentPort: RemoteLinkPort {
        func started(_ transfer: LinkTransfer) -> UInt32 { .max }
        func nextTransfer(now: UInt64) -> LinkTransfer? { nil }
        func arrived(answer: UInt32) -> UInt32 { .max }
    }

    private func makeCore(
        _ rom: Data, model: HardwareModel = .automatic, answer: KnockAnswer? = SameBoyKnockTests.answer
    ) throws -> SameBoyAdapter {
        let core = try XCTUnwrap(SameBoyCoreFactory(knockAnswer: answer).makeCore() as? SameBoyAdapter)
        try core.setHardwareModel(model)
        core.setButtonBounce(false)
        try core.loadImage(rom, system: .gameBoyColor)
        try core.skipBootAnimation()
        return core
    }

    private func run(_ core: SameBoyAdapter, frames: Int) throws {
        for _ in 0..<frames { _ = try core.runFrame(input: .init()) }
    }

    private func read(_ core: SameBoyAdapter, _ address: UInt16, _ count: Int) -> [UInt8] {
        (0..<count).map { core.readMemory(address + UInt16($0)) ?? 0 }
    }
}
