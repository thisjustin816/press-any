import EmulationCore
import Foundation

/// What two devices send each other after every frame while their consoles face each other. It
/// arrives complete and in order.
public struct RemoteLightPacket: Equatable, Sendable {
    /// Counts the times its sender changed something it had sent.
    var revision = 0
    /// The newest of the receiver's revisions its sender had seen.
    var heard = 0
    /// When the sender's light went on and out by turns, from change number `first` on, in place of
    /// any sent before with those numbers.
    var first = 0
    var changes: [UInt64] = []
    /// The sender's clock. Its light has no other change before this.
    var time: UInt64 = 0
    /// The moment up to which its run used the receiver's light as it had been sent.
    var agreedTime: UInt64 = 0
    /// How far the sender's clock is ahead of the receiver's as it last heard it.
    var lead: Int64 = 0
}

/// Two consoles on two devices that see each other's infrared light.
///
/// Light has no words to answer: a game times flashes to a few microseconds and expects the other
/// console's within a millisecond. So both run on one clock, each playing on as if the other's
/// light stayed as it was. When a change arrives, the console goes back to that moment and plays on
/// from there with it, which can change its own light in turn. Light takes effect only after it
/// falls, so each exchange makes the two runs right for longer, and the games never see the delay.
/// Frames stay provisional until both runs used the same light.
///
/// It belongs to the queue its core runs on.
final class RemoteLight: RemoteLightPort {
    private struct Frame {
        var snapshot: any LinkSnapshot
        var time: UInt64
        var ownChanges: Int
        var input: EmulatorInputState
    }

    private(set) var statistics = RemoteCable.Statistics()
    /// Whether the game has sent a byte through its link port, as it would to a cable.
    private(set) var hasSentByte = false
    private let core: any RemoteLightCapability
    private let longestRewind: Int

    /// This console's changes in the run so far, and the ones from before a rewind that the replay
    /// hasn't come to yet.
    private var own: [UInt64] = []
    private var replayed: ArraySlice<UInt64> = []
    private var others: [UInt64] = []
    private var sent = 0
    /// Up to when the other device was told of every change.
    private var sentTime: UInt64 = 0
    private var revision = 0
    /// The moments changed in the revisions the other device may not have seen.
    private var changed: [(revision: Int, time: UInt64)] = []
    private var latest = RemoteLightPacket()
    private var settledTime: UInt64 = 0
    private var frames: [Frame] = []
    private var spareSnapshots: [any LinkSnapshot] = []
    private var rewindTime: UInt64?
    private var framesSinceWait = 0

    init(core: any RemoteLightCapability, longestRewind: Int = 16) throws {
        self.core = core
        self.longestRewind = longestRewind
        try core.faceRemoteConsole(port: self)
    }

    /// Whether both runs are right as far as they both go. Once neither device plays on, that's for good.
    var isSettled: Bool { rewindTime == nil && settledTime >= min(core.linkTime, latest.time) }

    func settledSave() throws -> Data { try core.save(at: frames.first?.snapshot, spares: &spareSnapshots) }

    /// Ends it, going back to the last moment both runs agree on.
    func end() throws {
        defer { core.disconnectRemoteCable() }
        if let first = frames.first { try core.restoreLinkSnapshot(first.snapshot) }
        frames = []
    }

    // MARK: Frames

    func receive(_ packet: RemoteLightPacket) throws {
        guard follows(packet) else { throw RemoteCableError.outOfStep }
        let before = others[packet.first...]
        // The first moment that isn't what this console has played on with.
        let same = zip(before, packet.changes).prefix { $0 == $1 }.count
        let time = [before.dropFirst(same).first, packet.changes.dropFirst(same).first].compactMap { $0 }.min()
        others.replaceSubrange(packet.first..., with: packet.changes)
        if let time, time < core.linkTime { rewindTime = min(rewindTime ?? time, time) }
        latest = packet
        changed.removeAll { $0.revision <= packet.heard }
    }

    /// The other device's game or its app can be a changed one, so nothing it sends is taken on trust.
    private func follows(_ packet: RemoteLightPacket) -> Bool {
        // Neither device plays further than this past what the other has settled.
        let lastMoment = core.linkTime + UInt64(4 * longestRewind) * core.linkCyclesPerFrame
        guard packet.revision >= latest.revision, packet.heard >= latest.heard, packet.heard <= revision,
              packet.first >= 0, packet.first <= others.count, packet.time <= lastMoment,
              packet.agreedTime <= packet.time, packet.lead.magnitude < 1 << 60,
              // What both agreed on stays.
              packet.first == others.count || others[packet.first] >= settledTime else { return false }
        var before = max(settledTime, packet.first > 0 ? others[packet.first - 1] : 0)
        for time in packet.changes {
            guard time >= before, time <= packet.time else { return false }
            before = time
        }
        return true
    }

    /// Runs the next frame, or returns nil when this device has to let the other one catch up. While
    /// `isHolding` it only corrects the frames it has played.
    func runFrame(input: EmulatorInputState, isHolding: Bool = false) throws -> (frame: EmulatorVideoFrame?, packet: RemoteLightPacket) {
        if let time = rewindTime { try replay(from: time) }
        rewindTime = nil
        settle()
        // Both clocks started at 0, so the device that began first is ahead of the other for good
        // and would replay for both. Each hears of the other's lead a little late.
        let isAhead = (lead - latest.lead) / 2 > Int64(core.linkCyclesPerFrame) && framesSinceWait > 8
        var picture: EmulatorVideoFrame?
        if frames.count < longestRewind, !isAhead, !isHolding {
            picture = try play(input: input)
            statistics.frames += 1
            framesSinceWait += 1
        } else {
            statistics.waits += 1
            framesSinceWait = 0
        }
        // The console is past the moment of a change it once made and hasn't made again.
        if let time = replayed.first, core.linkTime > time { revise(from: time) }
        return (picture, makePacket())
    }

    private var lead: Int64 { Int64(core.linkTime) - Int64(latest.time) }

    private func play(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        let snapshot = try core.takeLinkSnapshot(reusing: spareSnapshots.popLast())
        frames.append(Frame(snapshot: snapshot, time: core.linkTime, ownChanges: own.count, input: input))
        return try core.runFrame(input: input)
    }

    private func replay(from time: UInt64) throws {
        guard let first = frames.lastIndex(where: { $0.time <= time }) else { throw RemoteCableError.outOfStep }
        let again = Array(frames[first...])
        frames.removeSubrange(first...)
        replayed = ArraySlice(own[again[0].ownChanges...] + replayed)
        own.removeSubrange(again[0].ownChanges...)
        try core.restoreLinkSnapshot(again[0].snapshot)
        spareSnapshots.append(contentsOf: again.map(\.snapshot))
        for frame in again { _ = try play(input: frame.input) }
        // These frames have been heard.
        while !core.drainAudio(maxFrames: 4096).isEmpty {}
        statistics.rewinds += 1
        statistics.replayedFrames += again.count
        statistics.deepestRewind = max(statistics.deepestRewind, again.count)
    }

    // MARK: The console's side

    func lightChanged(at time: UInt64) {
        if replayed.first == time {
            replayed.removeFirst()
        } else {
            revise(from: min(replayed.first ?? time, time))
        }
        own.append(time)
    }

    func otherLightChange(_ index: Int) -> UInt64? { index < others.count ? others[index] : nil }

    func sentWithoutCable() { hasSentByte = true }

    /// From `time` on the light isn't what it was. Counts if the other device was told otherwise.
    private func revise(from time: UInt64) {
        replayed = []
        guard own.count < sent || time < sentTime else { return }
        sent = min(sent, own.count)
        sentTime = min(sentTime, time)
        revision += 1
        changed.append((revision, time))
        statistics.changes += 1
    }

    // MARK: Agreement

    /// The other run is right up to `agreedTime`, unless this console has since changed light it
    /// used. As each run's light follows from the other's earlier light, both are then right.
    private func settle() {
        let sure = min(latest.agreedTime, core.linkTime, changed.map(\.time).min() ?? .max)
        settledTime = max(settledTime, sure)
        while let first = frames.first, (frames.count > 1 ? frames[1].time : core.linkTime) <= settledTime {
            spareSnapshots.append(first.snapshot)
            frames.removeFirst()
        }
    }

    private func makePacket() -> RemoteLightPacket {
        let packet = RemoteLightPacket(
            revision: revision, heard: latest.revision, first: sent, changes: Array(own.dropFirst(sent)),
            time: core.linkTime, agreedTime: min(core.linkTime, latest.time), lead: lead
        )
        // The other device may already have changes this run hasn't come to yet.
        sent = max(sent, own.count)
        sentTime = max(sentTime, core.linkTime)
        return packet
    }
}

extension RemoteLinkCapability {
    /// The save as it stood at `snapshot`, or as it is without one.
    func save(at snapshot: (any LinkSnapshot)?, spares: inout [any LinkSnapshot]) throws -> Data {
        guard let snapshot else { return try persistentSaveData() }
        let now = try takeLinkSnapshot(reusing: spares.popLast())
        defer { spares.append(now) }
        try restoreLinkSnapshot(snapshot)
        let save = Result { try persistentSaveData() }
        try restoreLinkSnapshot(now)
        return try save.get()
    }
}
