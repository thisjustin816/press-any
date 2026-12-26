import EmulationCore
@testable import EmulationSession
import EmulatorDomain
import Foundation
import XCTest

/// Milliseconds. `jitter` is an average on top of `delay`, and `pause` comes about once a second.
struct Delays {
    var delay = 3.0, jitter = 1.0, pause = 0.0

    /// 30 ms each way is far more than two phones in one room need.
    static let connections = [
        Delays(), Delays(delay: 8, jitter: 4), Delays(delay: 30, jitter: 10), Delays(delay: 8, jitter: 4, pause: 150),
    ]
}

/// Two consoles that share nothing but the packets they send, over a connection with delay, in
/// virtual time.
final class LinkedPair {
    let cores: [any RemoteLinkCapability]
    let connections: [RemoteConnection]
    private(set) var samples = [0, 0]
    private let delays: Delays
    private var mail: [[(arrives: Double, bytes: Data)]] = [[], []]
    private(set) var clock = 0.0
    private var seed: UInt64 = 7

    init(_ first: any RemoteLinkCapability, _ second: any RemoteLinkCapability, _ delays: Delays) throws {
        cores = [first, second]
        self.delays = delays
        connections = try [RemoteConnection(core: first, player: 0), RemoteConnection(core: second, player: 1)]
    }

    /// Runs until both consoles have played `frames`, each taking its buttons by its own frame.
    func run(frames: Int, input: (_ player: Int, _ frame: Int) -> EmulatorInputState) throws {
        var played = [0, 0]
        while played.contains(where: { $0 < frames }) {
            for player in 0..<2 {
                // The two screens don't refresh at the same moment.
                let now = clock + Double(player) * 7
                while let next = mail[player].first, next.arrives <= now {
                    try connections[player].receive(RemotePacket(decoding: next.bytes))
                    mail[player].removeFirst()
                }
                let (frame, packet) = try connections[player].runFrame(input: input(player, played[player]))
                if frame != nil { played[player] += 1 }
                samples[player] += cores[player].drainAudio(maxFrames: 4096).count
                var arrives = now + delays.delay - delays.jitter * log(1 - random())
                if random() < 16.74 / 1000 { arrives += delays.pause }
                mail[1 - player].append((max(arrives, mail[1 - player].last?.arrives ?? 0), packet.encoded))
            }
            clock += 16.74
            XCTAssertLessThan(clock, 60_000, "the consoles wait for each other")
            if clock >= 60_000 { return }
        }
    }

    /// SplitMix64, so every run is the same.
    private func random() -> Double {
        seed &+= 0x9e37_79b9_7f4a_7c15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}
