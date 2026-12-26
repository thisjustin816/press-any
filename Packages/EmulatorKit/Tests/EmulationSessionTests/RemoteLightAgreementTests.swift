import EmulationCore
@testable import EmulationSession
import EmulatorDomain
import Foundation
import XCTest

/// Two made-up consoles whose light and words depend on everything they saw before, so a wrong
/// moment changes all that follow. Like games, they flash for a while before they answer what they saw.
final class RemoteLightAgreementTests: XCTestCase {
    private static let usesInfrared: Schedule = { _ in .infrared }

    func testBothDevicesSawTheSameLightWheneverTheyStop() throws {
        for ticks in stride(from: 40, to: 400, by: 7) {
            let pair = try Pair(seed: UInt64(ticks), delay: 1 + ticks % 5, schedule: Self.usesInfrared)
            try pair.run(ticks: ticks)
            let saves = try pair.connections.map { try $0.settledSave() }
            for connection in pair.connections { try connection.unplug() }
            for player in 0..<2 { XCTAssertEqual(try pair.consoles[player].persistentSaveData(), saves[player]) }
            let shared = try pair.sharedHistory()
            XCTAssertEqual(shared.phases, 2)
            if ticks > 100 { XCTAssertGreaterThan(shared.events, ticks / 2, "after \(ticks)") }
        }
    }

    func testASaveOnlyGrows() throws {
        let pair = try Pair(seed: 3, delay: 4, schedule: Self.usesInfrared)
        var saves = [Data(), Data()]
        for _ in 0..<500 {
            try pair.run(ticks: 1)
            for player in 0..<2 {
                let save = try pair.connections[player].settledSave()
                XCTAssertTrue(save.starts(with: saves[player]))
                saves[player] = save
            }
        }
        for save in saves { XCTAssertGreaterThan(save.count, 3000) }
    }

    func testTheConsolesTurnBetweenCableAndInfraredTogether() throws {
        for seed in UInt64(0)..<12 {
            let pair = try Pair(seed: seed, delay: 1 + Int(seed % 4)) { frame in
                switch frame % 700 {
                case 0..<150: .cable
                case 150..<250: .neither
                case 250..<450: .infrared
                default: .neither
                }
            }
            for _ in 0..<5000 where pair.consoles.contains(where: { $0.state.frame < 1500 }) { try pair.run(ticks: 1) }
            for connection in pair.connections { try connection.unplug() }
            let shared = try pair.sharedHistory()
            XCTAssertEqual(shared.phases, 5, "seed \(seed)")
            for player in 0..<2 {
                let phases = pair.consoles[player].state.phases
                for (index, phase) in phases.enumerated() {
                    XCTAssertEqual(phase.isLight, index % 2 == 1)
                    XCTAssertGreaterThan(phase.words.count + phase.own.count, 20, "seed \(seed), phase \(index)")
                }
            }
        }
    }

    /// A game that keeps its sensor on all the time gets its cable back when it sends a byte.
    func testAByteBringsTheCableBack() throws {
        let pair = try Pair(seed: 4, delay: 2) { $0 < 200 ? .infrared : .both }
        try pair.run(ticks: 190)
        XCTAssertEqual(pair.connections.map(\.phase), [1, 1])
        try pair.run(ticks: 400)
        XCTAssertEqual(pair.connections.map(\.phase), [2, 2])
        for connection in pair.connections { try connection.unplug() }
        XCTAssertEqual(try pair.sharedHistory().phases, 3)
        XCTAssertGreaterThan(pair.consoles[0].state.phases[2].words.count, 200)
    }

    func testOneGameAloneKeepsTheCable() throws {
        let pair = try Pair(seed: 6, delay: 2, schedule: Self.usesInfrared)
        pair.consoles[1].schedule = { _ in .neither }
        try pair.run(ticks: 200)
        XCTAssertEqual(pair.connections.map(\.phase), [0, 0])
    }

    func testADeviceWaitsWhenTheOtherGoesQuiet() throws {
        let pair = try Pair(seed: 1, delay: 1, schedule: Self.usesInfrared)
        try pair.run(ticks: 100)
        var played = 0
        for _ in 0..<100 where try pair.connections[0].runFrame(input: .init()).frame != nil { played += 1 }
        XCTAssertLessThanOrEqual(played, 16)
    }

    func testDamagedPacketsAreRefused() throws {
        let pair = try Pair(seed: 2, delay: 2, schedule: Self.usesInfrared)
        var packets: [RemotePacket] = []
        try pair.run(ticks: 100) { packets.append($0) }
        for packet in packets { XCTAssertEqual(try RemotePacket(decoding: packet.encoded), packet) }
        let bytes = try XCTUnwrap(packets.last {
            guard case .light(let light) = $0.content else { return false }
            return light.changes.count > 1
        }).encoded
        for length in 0..<bytes.count { XCTAssertThrowsError(try RemotePacket(decoding: bytes.prefix(length))) }
        XCTAssertThrowsError(try RemotePacket(decoding: bytes + [0]))
        XCTAssertThrowsError(try RemotePacket(decoding: Data([1, 8, 0, 0, 0, 0, 0, 0, 0])), "an unknown flag")
    }

    /// Anyone near enough to connect can send anything.
    func testMadeUpPacketsNeverStopTheApp() throws {
        var random = SplitMix(state: 11)
        var refused = 0
        for round in 0..<600 {
            let pair = try Pair(seed: UInt64(round), delay: 2, schedule: Self.usesInfrared)
            var last: RemotePacket?
            try pair.run(ticks: 70) { last = $0 }
            var packet = try XCTUnwrap(last)
            guard case .light(var light) = packet.content else { return XCTFail("still on the cable") }
            let changes: [(Int) -> Void] = [
                { light.revision += $0 }, { light.heard += $0 }, { light.first += $0 }, { light.lead = Int64(truncatingIfNeeded: $0) },
                { light.time = UInt64(truncatingIfNeeded: $0) }, { light.time &+= UInt64(truncatingIfNeeded: $0) },
                { light.agreedTime = UInt64(truncatingIfNeeded: $0) }, { light.changes.append(UInt64(truncatingIfNeeded: $0)) },
                { light.changes.append(light.time &+ UInt64(truncatingIfNeeded: $0)) }, { _ in light.changes = [] },
                { packet.phase += $0 }, { packet.isHolding = $0 > 0 }, { packet.isSettled = $0 > 0 }, { packet.wantsInfrared = $0 > 0 },
            ]
            for _ in 0..<(1 + random.next() % 3) {
                let sizes = [1, -1, 3, -5, 40, 1000, 1 << 40, 1 << 61, -(1 << 61), .min]
                changes[Int(random.next() % UInt64(changes.count))](sizes[Int(random.next() % 10)])
            }
            packet.content = .light(light)
            do {
                for _ in 0..<20 {
                    try pair.connections[1].receive(packet)
                    _ = try pair.connections[1].runFrame(input: .init())
                }
            } catch {
                refused += 1
            }
        }
        XCTAssertGreaterThan(refused, 100)
    }

    // MARK: The consoles

    /// Which ports a game uses in the frame with this number.
    private enum Ports { case neither, cable, infrared, both }
    private typealias Schedule = @Sendable (Int) -> Ports

    private final class Console: RemoteLightCapability {
        struct Phase {
            var isLight: Bool
            /// When this console's light changed and when it saw the other's change.
            var own: [UInt64] = []
            var others: [UInt64] = []
            /// Who started each transfer, and player 0's and player 1's words.
            var words: [[UInt32]] = []
        }

        struct State {
            var time: UInt64 = 0
            var frame = 0
            var hash: UInt64
            /// What it flashes, decided from `hash` now and then.
            var plan: UInt64 = 0
            var isLit = false
            var seen = 0
            var phases: [Phase] = []
        }

        final class Snapshot: LinkSnapshot {
            let state: State
            init(_ state: State) { self.state = state }
        }

        var state: State
        var schedule: Schedule
        private let player: Int
        private weak var cable: (any RemoteLinkPort)?
        private weak var light: (any RemoteLightPort)?

        init(player: Int, seed: UInt64, schedule: @escaping Schedule) {
            self.player = player
            self.schedule = schedule
            state = State(hash: seed &* 31 &+ UInt64(player))
        }

        private func see(_ value: UInt64) {
            state.hash = (state.hash ^ value) &* 0x100_0000_01b3 ^ state.hash >> 29
        }

        func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
            let ports = schedule(state.frame)
            let last = state.phases.count - 1
            if state.frame % 10 == 0 { state.plan = state.hash }
            // What it saw can change how long a frame takes, as switching the screen off does.
            for slot in 0..<(light == nil ? 20 : 18 + Int(state.plan >> 9 % 5)) {
                if let light {
                    while let time = light.otherLightChange(state.seen), time < state.time {
                        state.seen += 1
                        state.phases[last].others.append(time)
                        see(time)
                    }
                    if ports == .infrared, (state.plan ^ state.time) &* 0x5851_f42d_4c95_7f2d >> 50 % 7 == 0 {
                        state.isLit.toggle()
                        state.phases[last].own.append(state.time)
                        light.lightChanged(at: state.time)
                    }
                    if ports == .both, slot == 5 { light.sentWithoutCable() }
                } else if let cable {
                    let word = UInt32(truncatingIfNeeded: state.hash >> 11) & 0xff
                    if let next = cable.nextTransfer(now: state.time), next.time <= state.time {
                        let other = cable.arrived(answer: word)
                        state.phases[last].words.append([0, other, word])
                        see(UInt64(other))
                    }
                    if player == 0, ports == .cable || ports == .both, slot == 5 {
                        let other = cable.started(LinkTransfer(value: word, mode: 0, time: state.time))
                        state.phases[last].words.append([0, word, other])
                        see(UInt64(other))
                    }
                }
                state.time += 50
            }
            state.frame += 1
            return EmulatorVideoFrame(width: 0, height: 0, bgra8888: Data(), emulatedNanoseconds: 16_742_706)
        }

        /// The game saves what it sees as it goes.
        func persistentSaveData() throws -> Data {
            var data = Data()
            for phase in state.phases {
                for time in phase.others { data.append(contentsOf: withUnsafeBytes(of: time, Array.init)) }
                for words in phase.words { data.append(contentsOf: words.map { UInt8(truncatingIfNeeded: $0) }) }
            }
            return data
        }

        var sensesInfrared: Bool {
            switch schedule(state.frame) {
            case .infrared, .both: true
            case .neither, .cable: false
            }
        }

        func faceRemoteConsole(port: any RemoteLightPort) throws {
            guard cable == nil, light == nil else { throw RemoteCableError.outOfStep }
            begin(isLight: true)
            light = port
            if state.isLit {
                state.phases[state.phases.count - 1].own.append(0)
                port.lightChanged(at: 0)
            }
        }

        func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws {
            guard cable == nil, light == nil else { throw RemoteCableError.outOfStep }
            begin(isLight: false)
            cable = port
        }

        private func begin(isLight: Bool) {
            state.phases.append(Phase(isLight: isLight))
            (state.time, state.seen) = (0, 0)
        }

        func disconnectRemoteCable() { (cable, light) = (nil, nil) }
        var linkTime: UInt64 { state.time }
        var linkCyclesPerFrame: UInt64 { 1000 }
        var linkMode: Int32 { 0 }
        func setOtherLinkMode(_ mode: Int32) {}
        func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot { Snapshot(state) }
        func restoreLinkSnapshot(_ snapshot: any LinkSnapshot) throws { state = (snapshot as! Snapshot).state }

        let descriptor = CoreDescriptor(identifier: "made-up", version: "1")
        let replacedDescriptors: Set<CoreDescriptor> = []
        let supportedSystems: Set<GameSystem> = [.gameBoy]
        let stateSerializationVersion = "none"
        func loadImage(_ rom: Data, system: GameSystem) throws {}
        func loadPersistentSave(_ data: Data?) throws {}
        func drainAudio(maxFrames: Int) -> [StereoSample] { [] }
        func setSpeed(_ speed: EmulationSpeed) {}
        func reset() throws {}
        func serializeState() throws -> Data { Data() }
        func deserializeState(_ data: Data) throws {}
    }

    private final class Pair {
        let consoles: [Console]
        let connections: [RemoteConnection]
        private var mail: [[(arrives: Int, packet: RemotePacket)]] = [[], []]
        private var tick = 0
        private var random: SplitMix
        private let delay: Int

        /// Packets take `delay` frames, and now and then up to 6 more.
        init(seed: UInt64, delay: Int, schedule: @escaping Schedule) throws {
            random = SplitMix(state: seed)
            self.delay = delay
            consoles = (0..<2).map { Console(player: $0, seed: seed, schedule: schedule) }
            connections = try consoles.enumerated().map { try RemoteConnection(core: $1, player: $0) }
        }

        func run(ticks: Int, each: (RemotePacket) -> Void = { _ in }) throws {
            for _ in 0..<ticks {
                for player in 0..<2 {
                    while let next = mail[player].first, next.arrives <= tick {
                        try connections[player].receive(next.packet)
                        mail[player].removeFirst()
                    }
                    let packet = try connections[player].runFrame(input: .init()).packet
                    each(packet)
                    let late = random.next() % 40 == 0 ? Int(random.next() % 6) : 0
                    mail[1 - player].append((max(tick + delay + late, mail[1 - player].last?.arrives ?? 0), packet))
                }
                tick += 1
            }
        }

        struct Disagreement: Error { var phase: Int }

        /// How much both went through, or an error when they differ on any of it.
        func sharedHistory() throws -> (phases: Int, events: Int) {
            let phases = consoles.map(\.state.phases)
            guard phases[0].count == phases[1].count else { throw Disagreement(phase: -1) }
            var events = 0
            for (index, (here, there)) in zip(phases[0], phases[1]).enumerated() {
                // One device's clock can stop a little before the other's.
                func agree<Event: Equatable>(_ a: [Event], _ b: [Event], within: Int) -> Bool {
                    events += min(a.count, b.count)
                    return zip(a, b).allSatisfy(==) && abs(a.count - b.count) <= within
                }
                guard here.isLight == there.isLight, agree(here.own, there.others, within: 80), agree(there.own, here.others, within: 80),
                      agree(here.words, there.words, within: index == phases[0].count - 1 ? 16 : 0) else { throw Disagreement(phase: index) }
            }
            return (phases[0].count, events)
        }
    }
}
