import EmulationCore
@testable import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest

/// Two made-up consoles whose words depend on everything received before that frame, so a wrong one
/// changes all that follow.
final class RemoteCableAgreementTests: XCTestCase {
    /// A trade must never be kept on one device and lost on the other, whenever the cable comes out.
    func testBothDevicesKeepTheSameHistoryWheneverTheCableComesOut() throws {
        for ticks in stride(from: 40, to: 400, by: 7) {
            let pair = try Pair(seed: UInt64(ticks), delay: 1 + ticks % 5)
            try pair.run(ticks: ticks)
            let saves = try pair.cables.map { try $0.settledSave() }
            for cable in pair.cables { try cable.unplug() }
            for player in 0..<2 {
                XCTAssertFalse(pair.consoles[player].isPlugged)
                XCTAssertEqual(try pair.consoles[player].persistentSaveData(), saves[player])
            }
            XCTAssertNoThrow(try pair.sharedHistory(), "after \(ticks)")
            if ticks > 100 { XCTAssertGreaterThan(try pair.sharedHistory(), ticks / 4, "after \(ticks)") }
        }
    }

    /// Once a device writes a save, no word that comes later may change it.
    func testASaveOnlyGrows() throws {
        let pair = try Pair(seed: 3, delay: 4)
        var saves = [Data(), Data()]
        for _ in 0..<600 {
            try pair.run(ticks: 1)
            for player in 0..<2 {
                let save = try pair.cables[player].settledSave()
                XCTAssertTrue(save.starts(with: saves[player]))
                saves[player] = save
            }
        }
        for save in saves { XCTAssertGreaterThan(save.count, 600) }
    }

    /// In these runs a replay comes back to words with a known echo that both devices had agreed on.
    func testADeviceNeverTakesBackWhatItAgreedTo() throws {
        for seed in UInt64(18)..<36 {
            let pair = try Pair(seed: seed, delay: 1, latest: seed % 2 == 0 ? 12 : 6)
            XCTAssertNoThrow(try pair.run(ticks: 500), "seed \(seed)")
            for cable in pair.cables { try cable.unplug() }
            XCTAssertNoThrow(try pair.sharedHistory(), "seed \(seed)")
        }
    }

    /// A game that sends a word at a time can miss one of two that come together.
    func testSpacedTransfersDontArriveTogether() throws {
        for seed in UInt64(0)..<20 {
            let pair = try Pair(seed: seed, delay: 2 + Int(seed % 3), habit: .oneAtATime)
            try pair.run(ticks: 500)
            for cable in pair.cables { try cable.unplug() }
            let times = pair.consoles[1 - Int(seed % 2)].state.times
            XCTAssertGreaterThan(times.count, 60)
            let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
            XCTAssertGreaterThan(gaps.min() ?? 0, 400, "seed \(seed)")
        }
    }

    /// With both starting transfers, a word is always on its way and nothing is ever settled for both
    /// at one moment.
    func testTwoGamesCallingEachOtherKeepRunning() throws {
        for delay in 1...3 {
            let pair = try Pair(seed: 1, delay: delay, habit: .calls)
            try pair.run(ticks: 500)
            for cable in pair.cables {
                XCTAssertGreaterThan(cable.statistics.frames, 450, "delay \(delay)")
                try cable.unplug()
            }
            XCTAssertGreaterThan(try pair.sharedHistory(), 800, "delay \(delay)")
        }
    }

    func testReadingTheSaveChangesNothing() throws {
        let logs = try [false, true].map { reads in
            let pair = try Pair(seed: 5, delay: 3)
            for _ in 0..<200 {
                try pair.run(ticks: 1)
                if reads { for cable in pair.cables { _ = try cable.settledSave() } }
            }
            return pair.consoles.map(\.state.log)
        }
        XCTAssertEqual(logs[0], logs[1])
    }

    func testADeviceWaitsWhenTheOtherGoesQuiet() throws {
        let pair = try Pair(seed: 1, delay: 1)
        try pair.run(ticks: 100)
        var played = 0
        for _ in 0..<100 where try pair.cables[0].runFrame(input: .init()).frame != nil { played += 1 }
        XCTAssertLessThanOrEqual(played, 16)
    }

    func testAPacketSurvivesTheTrip() throws {
        let pair = try Pair(seed: 9, delay: 3)
        var most = 0
        try pair.run(ticks: 300) { packet in
            XCTAssertEqual(try? RemotePacket(decoding: self.encoded(packet)).content, .cable(packet))
            most = max(most, packet.transfers.count)
        }
        XCTAssertGreaterThan(most, 1)
        var extremes = RemoteCablePacket()
        extremes.mode = -1
        extremes.time = 1 << 59
        extremes.answers = [0, .max]
        extremes.transfers = [
            .init(transfer: LinkTransfer(value: .max, mode: -1, time: .max), received: 5),
            .init(transfer: LinkTransfer(value: 0, mode: 3, time: 0), received: 0),
        ]
        XCTAssertEqual(try RemotePacket(decoding: encoded(extremes)).content, .cable(extremes))
    }

    func testDamagedPacketsAreRefused() throws {
        let pair = try Pair(seed: 2, delay: 2)
        var packets: [RemoteCablePacket] = []
        try pair.run(ticks: 60) { packets.append($0) }
        let bytes = encoded(try XCTUnwrap(packets.last { $0.transfers.count > 1 }))
        for length in 0..<bytes.count {
            XCTAssertThrowsError(try RemotePacket(decoding: bytes.prefix(length)))
        }
        XCTAssertThrowsError(try RemotePacket(decoding: bytes + [0]))
        XCTAssertThrowsError(try RemotePacket(decoding: Data(repeating: 0xff, count: 40)))
        // A count no device could need.
        XCTAssertThrowsError(try RemotePacket(decoding: Data(repeating: 0, count: 12) + [0xff, 0xff, 0xff, 0x7f]))
    }

    private func encoded(_ packet: RemoteCablePacket) -> Data { RemotePacket(content: .cable(packet)).encoded }

    /// Anyone near enough to connect can send anything.
    func testMadeUpPacketsNeverStopTheApp() throws {
        var random = SplitMix(state: 11)
        var refused = 0
        for round in 0..<400 {
            let pair = try Pair(seed: UInt64(round), delay: 2)
            var last: RemoteCablePacket?
            try pair.run(ticks: 30) { last = $0 }
            let changes: [(inout RemoteCablePacket, Int) -> Void] = [
                { $0.revision += $1 }, { $0.heard += $1 }, { $0.firstTransfer += $1 }, { $0.firstAnswer += $1 },
                { $0.agreed.own += $1 }, { $0.agreed.others += $1 }, { $0.waits += $1 },
                { $0.time = UInt64(truncatingIfNeeded: $1) }, { $0.agreedTime = UInt64(truncatingIfNeeded: $1) },
                { $0.answers.append(UInt32(truncatingIfNeeded: $1)) }, { packet, _ in packet.transfers = [] },
                { $0.transfers.append(.init(transfer: LinkTransfer(value: 1, mode: 0, time: UInt64(truncatingIfNeeded: $1)), received: $1)) },
            ]
            var packet = try XCTUnwrap(last)
            for _ in 0..<(1 + random.next() % 3) {
                let sizes = [1, -1, 3, -5, 40, 1000, 1 << 40, 1 << 61, -(1 << 61)]
                changes[Int(random.next() % UInt64(changes.count))](&packet, sizes[Int(random.next() % 9)])
            }
            do {
                for _ in 0..<20 {
                    try pair.cables[1].receive(packet)
                    _ = try pair.cables[1].runFrame(input: .init())
                }
            } catch {
                refused += 1
            }
        }
        XCTAssertGreaterThan(refused, 100)
    }

    // MARK: The consoles

    /// The one that drives the cable starts a burst of transfers a frame, longer or shorter by what it
    /// received. A burst begins with a checksum of the one before, which both sides send alike.
    private final class Console: RemoteLinkCapability {
        /// How it starts transfers. Consoles that call both do, over and over, until one listens.
        enum Habit { case bursts, oneAtATime, calls }

        struct State {
            var time: UInt64 = 0
            var hash: UInt64
            var sum: UInt32 = 0
            var latestTransfer: UInt64 = 0
            /// Every word this console sent and got, by who started the transfer.
            var log: [[UInt32]] = []
            var times: [UInt64] = []
        }

        final class Snapshot: LinkSnapshot {
            var state: State
            init(_ state: State) { self.state = state }
        }

        var state: State
        private(set) var isPlugged = false
        private let player: Int
        private let drivesCable: Bool
        private let habit: Habit
        private weak var port: (any RemoteLinkPort)?

        init(player: Int, seed: UInt64, habit: Habit) {
            self.player = player
            self.habit = habit
            drivesCable = habit == .calls || seed % 2 == player
            state = State(hash: seed &* 31 &+ UInt64(player))
        }

        private func trade(starter: Int, _ words: (own: UInt32, other: UInt32)) {
            state.log.append([UInt32(starter), player == 0 ? words.own : words.other, player == 0 ? words.other : words.own])
            state.times.append(state.time)
            state.latestTransfer = state.time
            state.sum = (state.sum &* 31 &+ words.own &+ words.other) & 0xffff
            state.hash = (state.hash ^ UInt64(words.other)) &* 0x100_0000_01b3 ^ state.hash >> 29
        }

        func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
            let plan = state.hash
            // Once every few frames, at a moment that depends on what was received.
            let spaced = (plan ^ state.time) &* 0x5851_f42d_4c95_7f2d >> 50 % 20
            for slot in UInt64(0)..<20 {
                state.time += 50
                let word = UInt32(truncatingIfNeeded: (plan ^ slot) &* 0x5851_f42d_4c95_7f2d >> 40) & 0xff
                let takes = port?.nextTransfer(now: state.time).map { $0.time <= state.time } ?? false
                let isTime = switch habit {
                case .bursts: slot <= plan >> 20 % 5
                case .oneAtATime: slot == spaced && slot < 10
                case .calls: slot == 5
                }
                let starts = drivesCable && isTime
                guard let port, takes || starts else { continue }
                let isFirst = state.time - state.latestTransfer > 200
                let own = habit == .calls ? 1 : isFirst ? state.sum : word
                if isFirst { state.sum = 0 }
                if takes { trade(starter: 1 - player, (own, port.arrived(answer: own))) }
                if starts { trade(starter: player, (own, port.started(LinkTransfer(value: own, mode: 0, time: state.time)))) }
            }
            return EmulatorVideoFrame(width: 0, height: 0, bgra8888: Data(), emulatedNanoseconds: 16_742_706)
        }

        /// The game saves as it goes.
        func persistentSaveData() throws -> Data { Data(state.log.flatMap { $0.map { UInt8(truncatingIfNeeded: $0) } }) }

        func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws {
            self.port = port
            isPlugged = true
        }
        func disconnectRemoteCable() {
            port = nil
            isPlugged = false
        }
        var linkTime: UInt64 { state.time }
        var linkCyclesPerFrame: UInt64 { 1000 }
        var linkMode: Int32 { 0 }
        func setOtherLinkMode(_ mode: Int32) {}
        func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot {
            guard let old = old as? Snapshot else { return Snapshot(state) }
            old.state = state
            return old
        }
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
        let cables: [RemoteCable]
        private var mail: [[(arrives: Int, packet: RemoteCablePacket)]] = [[], []]
        private var tick = 0
        private var random: SplitMix
        private let delay: Int
        private let latest: Int

        /// Packets take `delay` frames, and now and then up to `latest` more.
        init(seed: UInt64, delay: Int, latest: Int = 6, habit: Console.Habit = .bursts) throws {
            random = SplitMix(state: seed)
            self.latest = latest
            self.delay = delay
            consoles = (0..<2).map { Console(player: $0, seed: seed, habit: habit) }
            cables = try consoles.enumerated().map { try RemoteCable(core: $1, player: $0) }
        }

        func run(ticks: Int, each: (RemoteCablePacket) -> Void = { _ in }) throws {
            for _ in 0..<ticks {
                for player in 0..<2 {
                    while let next = mail[player].first, next.arrives <= tick {
                        try cables[player].receive(next.packet)
                        mail[player].removeFirst()
                    }
                    let packet = try cables[player].runFrame(input: .init()).packet
                    each(packet)
                    let late = random.next() % 40 == 0 ? Int(random.next() % UInt64(latest)) : 0
                    mail[1 - player].append((max(tick + delay + late, mail[1 - player].last?.arrives ?? 0), packet))
                }
                tick += 1
            }
        }

        struct Disagreement: Error { var at: Int }

        /// How many transfers both went through, or an error when they differ on one. Each device
        /// can have gone through the last few of one side's transfers before the other side's.
        func sharedHistory() throws -> Int {
            var shared = 0
            for starter in 0..<2 {
                let logs = consoles.map { $0.state.log.filter { $0[0] == UInt32(starter) } }
                for (at, words) in zip(logs[0], logs[1]).enumerated() where words.0 != words.1 { throw Disagreement(at: at) }
                shared += min(logs[0].count, logs[1].count)
            }
            return shared
        }
    }
}

struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
