import EmulationCore
import Foundation

/// What two devices send each other after every frame. It arrives complete and in order.
public struct RemoteCablePacket: Equatable, Sendable {
    /// A transfer its sender started, and how many of the receiver's had reached the sender by then.
    public struct Transfer: Equatable, Sendable {
        public var transfer: LinkTransfer
        public var received: Int

        /// A replay can start the same transfer a few cycles sooner or later.
        func isAlmost(_ other: Transfer, within cycles: UInt64) -> Bool {
            transfer.value == other.transfer.value && transfer.mode == other.transfer.mode && received == other.received
                && max(transfer.time, other.transfer.time) - min(transfer.time, other.transfer.time) <= cycles
        }
    }

    /// Counts the times its sender changed something it had sent.
    var revision = 0
    /// The newest of the receiver's revisions its sender had seen.
    var heard = 0
    /// Every transfer from `firstTransfer` on, in place of any sent before with those numbers.
    var firstTransfer = 0
    var transfers: [Transfer] = []
    /// The sender's sides of the receiver's transfers that have reached it, in the same way.
    var firstAnswer = 0
    var answers: [UInt32] = []
    /// How far the sender's run agrees with everything it has received.
    var agreed = RemoteCable.Position()
    /// The sender's clock.
    var time: UInt64 = 0
    /// The moment on it up to which its run agrees.
    var agreedTime: UInt64 = 0
    /// How many frames the sender has let pass without playing on.
    var waits = 0
    /// The serial port mode its game had settled on.
    var mode: Int32 = -1
}

public enum RemoteCableError: Error, Equatable {
    case outOfStep
    case unreadablePacket
}

/// One end of a link cable between two devices that each run only their own game.
///
/// A real cable carries a word each way within a fraction of a millisecond, many times a frame, and
/// a radio can't. So a console that starts a transfer doesn't wait for the other's word: it plays on
/// with a guess, and when the real word turns out different it goes back to that frame and plays it
/// again. A transfer from the other device reaches this console a little later than it started,
/// which a game can't tell from a slower partner. Frames stay provisional until both devices' runs
/// agree on every word, and only then may a save be kept.
///
/// It belongs to the queue its core runs on.
public final class RemoteCable: RemoteLinkPort, @unchecked Sendable {
    /// A point in the shared history: how many transfers each device had started.
    public struct Position: Equatable, Sendable {
        /// By the device this belongs to.
        var own = 0
        /// By the other device.
        var others = 0
    }

    public struct Statistics: Equatable, Sendable {
        public var frames = 0
        public var waits = 0
        public var rewinds = 0
        public var replayedFrames = 0
        public var changes = 0
        public var deepestRewind = 0
    }

    private struct Frame {
        var snapshot: any LinkSnapshot
        var time: UInt64
        /// Transfers before the frame.
        var position: Position
        var input: EmulatorInputState
        var otherMode: Int32
        var mode: Int32
    }

    public private(set) var statistics = Statistics()
    private let core: any RemoteLinkCapability
    private let longestRewind: Int

    /// Transfers this console started. Past `position.own` are ones from before a rewind that the
    /// replay hasn't come to yet.
    private var started = History<RemoteCablePacket.Transfer>()
    /// The other device's sides of them as it last sent them, and the ones this console played on with.
    private var answers = History<UInt32>()
    private var used = History<UInt32>()
    /// The other device's transfers as it last sent them, the words this console played on with, when
    /// each reached it, and its own sides.
    private var arrivals = History<RemoteCablePacket.Transfer>()
    private var taken = History<UInt32>()
    private var arrivalTimes = History<UInt64>()
    private var replies = History<UInt32>()
    /// What this console has been through.
    private var position = Position()
    private var frames: [Frame] = []
    private var spareSnapshots: [any LinkSnapshot] = []

    private var sentTransfers = 0
    private var sentReplies = 0
    private var revision = 0
    /// What was changed in the revisions the other device may not have seen.
    private var changes: [(revision: Int, from: Position)] = []
    private var latest = RemoteCablePacket()
    /// The last point both runs are known to agree on.
    private var settled = Position()
    private var settledMode: Int32 = -1
    /// What this device has told the other it agrees with, as far as that still stands.
    private var agreedTo = Position()
    private var echoes = EchoFinder()
    /// Added to the other console's clock to get this one's.
    private var clockOffset: Int64?
    private var spareTime: [Int64] = []
    private var rewindTo: Int?
    private var offeredTime: UInt64 = 0

    /// `player` is 0 on one device and 1 on the other.
    public init(core: any RemoteLinkCapability, player: Int, longestRewind: Int = 16) throws {
        self.core = core
        self.longestRewind = longestRewind
        try core.connectRemoteCable(player: player, port: self)
        settledMode = core.linkMode
    }

    /// Frames that a word still on its way could change.
    public var provisionalFrames: Int { frames.count }

    /// The transfers either console has started.
    var transfers: Int { started.count + arrivals.count }

    /// Whether both runs agree on every transfer started so far. Once neither device plays on, that's
    /// for good.
    var isSettled: Bool {
        rewindTo == nil && !hasUnplayedTransfers && agreed == position && latest.heard == revision
            && latest.agreed == Position(own: position.others, others: position.own)
    }

    private var hasUnplayedTransfers: Bool { position.others < arrivals.count || position.own < started.count }

    /// The save as it stood at the last moment both devices agree on.
    public func settledSave() throws -> Data { try core.save(at: frames.first?.snapshot, spares: &spareSnapshots) }

    /// Takes the cable out. The console goes back to the last moment both devices agree on, or one
    /// could keep a trade that the other never finished.
    public func unplug() throws {
        defer { core.disconnectRemoteCable() }
        if let first = frames.first { try core.restoreLinkSnapshot(first.snapshot) }
        frames = []
    }

    // MARK: Frames

    /// Throws when the packet can't follow the ones before it. The cable has to come out then.
    public func receive(_ packet: RemoteCablePacket) throws {
        guard follows(packet) else { throw RemoteCableError.outOfStep }
        latest = packet
        changes.removeAll { $0.revision <= packet.heard }
        // A replay takes each transfer at the moment it first came. One that has moved needs a new
        // moment, or it comes in on the heels of the one before.
        let moved = firstMoved(by: packet)
        arrivals.replace(from: packet.firstTransfer, with: packet.transfers)
        arrivalTimes.removeAll(from: min(moved, arrivals.count))
        if moved < position.others { rewind { $0.position.others <= moved } }
        answers.replace(from: packet.firstAnswer, with: packet.answers)
        agreedTo.others = min(agreedTo.others, packet.firstTransfer)
        agreedTo.own = min(agreedTo.own, packet.firstAnswer)
        adjustClock(packet)

        for index in settled.own..<max(settled.own, min(position.own, answers.count)) where used[index] != side(ofOwn: index) {
            rewind { $0.position.own <= index }
            break
        }
        for index in settled.others..<position.others {
            if index < arrivals.count, taken[index] == side(ofOthers: index, own: replies[index]) { continue }
            if index >= arrivals.count { arrivalTimes.removeAll(from: index) }
            rewind { $0.position.others <= index }
            break
        }
        // A transfer that comes much too late goes in where it belongs, or the game could give up on
        // the cable.
        if position.others < arrivals.count {
            let time = expectedTime(of: position.others)
            if core.linkTime > time + core.linkCyclesPerFrame, frames.contains(where: { $0.time <= time }) { rewind { $0.time <= time } }
        }
    }

    /// The first transfer already timed here that its sender now starts at another moment.
    private func firstMoved(by packet: RemoteCablePacket) -> Int {
        let end = min(arrivals.count, arrivalTimes.count)
        guard packet.firstTransfer < end else { return .max }
        for (index, new) in zip(packet.firstTransfer..<end, packet.transfers) {
            let times = (arrivals[index].transfer.time, new.transfer.time)
            if max(times.0, times.1) - min(times.0, times.1) > core.linkCyclesPerFrame / 16 { return index }
        }
        return .max
    }

    /// The other device's game or its app can be a changed one, so nothing it sends is taken on trust.
    private func follows(_ packet: RemoteCablePacket) -> Bool {
        let transfers = packet.firstTransfer + packet.transfers.count
        let answered = packet.firstAnswer + packet.answers.count
        // Clocks can step back a little after a replay. Up to this they can be added and subtracted.
        let lastMoment: UInt64 = 1 << 60
        return packet.revision >= latest.revision && packet.heard >= latest.heard && packet.heard <= revision
            && packet.firstTransfer >= settled.others && packet.firstTransfer <= arrivals.count
            && packet.firstAnswer >= settled.own && packet.firstAnswer <= answers.count
            && packet.agreed.own >= settled.others && packet.agreed.own <= transfers
            && packet.agreed.others >= settled.own && packet.agreed.others <= answered
            && packet.waits >= latest.waits && packet.waits - statistics.waits < 1 << 30
            && packet.time < lastMoment && packet.agreedTime < lastMoment
            && packet.transfers.allSatisfy { $0.transfer.time < lastMoment }
    }

    /// Runs the next frame, or returns nil when this device has to let the other one catch up. While
    /// `isHolding` it plays on only to finish the transfers already started.
    public func runFrame(input: EmulatorInputState, isHolding: Bool = false) throws -> (frame: EmulatorVideoFrame?, packet: RemoteCablePacket) {
        if let first = rewindTo { try replay(from: first) }
        rewindTo = nil
        settle()
        var picture: EmulatorVideoFrame?
        // When the other device has waited, this one waits as long, unless that would keep the other
        // from the answers it is waiting for.
        let isAhead = latest.waits > statistics.waits || clockOffset != nil && core.linkTime > toOwnTime(latest.time) + 3 * core.linkCyclesPerFrame
        if frames.count < longestRewind, isHolding ? hasUnplayedTransfers : !isAhead || position.others < arrivals.count {
            picture = try play(input: input, otherMode: latest.mode)
            statistics.frames += 1
            settle()
        } else {
            statistics.waits += 1
        }
        // A replay that no longer starts a transfer it once sent has to take it back.
        if position.own < started.count, core.linkTime > started[position.own].transfer.time + core.linkCyclesPerFrame / 4 {
            started.removeAll(from: position.own)
            changedStarted(from: position.own)
        }
        return (picture, makePacket())
    }

    private func play(input: EmulatorInputState, otherMode: Int32) throws -> EmulatorVideoFrame {
        core.setOtherLinkMode(otherMode)
        let snapshot = try core.takeLinkSnapshot(reusing: spareSnapshots.popLast())
        frames.append(Frame(
            snapshot: snapshot, time: core.linkTime, position: position, input: input, otherMode: otherMode, mode: -1
        ))
        let picture = try core.runFrame(input: input)
        frames[frames.count - 1].mode = core.linkMode
        return picture
    }

    private func rewind(to isEarlyEnough: (Frame) -> Bool) {
        guard !frames.isEmpty else { return }
        let index = frames.lastIndex(where: isEarlyEnough) ?? 0
        rewindTo = min(rewindTo ?? index, index)
    }

    private func replay(from first: Int) throws {
        let replayed = Array(frames[first...])
        frames.removeSubrange(first...)
        position = replayed[0].position
        used.removeAll(from: position.own)
        taken.removeAll(from: position.others)
        try core.restoreLinkSnapshot(replayed[0].snapshot)
        spareSnapshots.append(contentsOf: replayed.map(\.snapshot))
        for frame in replayed { _ = try play(input: frame.input, otherMode: frame.otherMode) }
        // These frames have been heard.
        while !core.drainAudio(maxFrames: 4096).isEmpty {}
        statistics.rewinds += 1
        statistics.replayedFrames += replayed.count
        statistics.deepestRewind = max(statistics.deepestRewind, replayed.count)
    }

    // MARK: The console's side

    public func started(_ transfer: LinkTransfer) -> UInt32 {
        let index = position.own
        let entry = RemoteCablePacket.Transfer(transfer: transfer, received: position.others)
        if index == started.count {
            started.append(entry)
        } else if started[index] != entry, !started[index].isAlmost(entry, within: core.linkCyclesPerFrame / 16) {
            started[index] = entry
            changedStarted(from: index)
        }
        let answer = index < answers.count ? side(ofOwn: index) : guess(for: index)
        used.append(answer)
        position.own += 1
        return answer
    }

    public func nextTransfer(now: UInt64) -> LinkTransfer? {
        let index = position.others
        guard index < arrivals.count else { return nil }
        var transfer = arrivals[index].transfer
        transfer.time = index < arrivalTimes.count ? arrivalTimes[index] : arrivalTime(of: index, now: now)
        offeredTime = transfer.time
        return transfer
    }

    public func arrived(answer: UInt32) -> UInt32 {
        let index = position.others
        if index == replies.count {
            replies.append(answer)
        } else if replies[index] != answer {
            replies[index] = answer
            if index < sentReplies {
                sentReplies = index
                changed(from: Position(own: .max, others: index))
            }
        }
        if index == arrivalTimes.count { arrivalTimes.append(offeredTime) }
        let value = side(ofOthers: index, own: answer)
        taken.append(value)
        position.others += 1
        return value
    }

    private func changedStarted(from index: Int) {
        guard index < sentTransfers else { return }
        sentTransfers = index
        changed(from: Position(own: index, others: .max))
    }

    private func changed(from position: Position) {
        revision += 1
        changes.append((revision, position))
        statistics.changes += 1
    }

    // MARK: Words

    /// The other device's side of this one's transfer, which it has sent.
    private func side(ofOwn index: Int) -> UInt32 {
        // A word depends on the ones before it, so it is sure once those are agreed on.
        let isSure = index < agreedTo.own || index <= min(latest.agreed.others, changes.map(\.from.own).min() ?? .max)
        if !isSure, echoes.isEcho(at: slot(of: index, in: started)) { return started[index].transfer.value }
        return answers[index]
    }

    private func side(ofOthers index: Int, own: UInt32) -> UInt32 {
        if index >= agreedTo.others, index > latest.agreed.own, echoes.isEcho(at: slot(of: index, in: arrivals)) { return own }
        return arrivals[index].transfer.value
    }

    /// Games repeat themselves, so this takes the word that followed the longest run like the latest one.
    private func guess(for index: Int) -> UInt32 {
        if echoes.isEcho(at: slot(of: index, in: started)) { return started[index].transfer.value }
        let count = used.count
        guard count > used.base else { return .max }
        var best = used[count - 1], longest = 0
        for candidate in stride(from: count - 1, to: max(used.base, count - 160), by: -1) {
            var length = 0
            while length < 24, candidate - 1 - length >= used.base, used[candidate - 1 - length] == used[count - 1 - length] {
                length += 1
            }
            if length > longest { (best, longest) = (used[candidate], length) }
        }
        return best
    }

    /// Where a transfer stands in its burst, or nil when the game sends them evenly.
    private func slot(of index: Int, in transfers: History<RemoteCablePacket.Transfer>) -> Int? {
        var shortest = UInt64.max
        for slot in 0..<32 where index - slot > transfers.base {
            let gap = transfers[index - slot].transfer.time &- transfers[index - slot - 1].transfer.time
            if slot > 0, gap / 2 > shortest { return slot }
            // The first of a burst has nothing shorter after it to go by yet.
            if slot == 0, index - 2 >= transfers.base {
                let before = transfers[index - 1].transfer.time &- transfers[index - 2].transfer.time
                if gap / 2 > before { return 0 }
            }
            shortest = min(shortest, gap)
        }
        return nil
    }

    // MARK: Time

    /// A moment on the other console's clock, on this one's.
    private func toOwnTime(_ time: UInt64) -> UInt64 {
        UInt64(max(0, Int64(time) + (clockOffset ?? 0)))
    }

    private func expectedTime(of index: Int) -> UInt64 {
        toOwnTime(arrivals[index].transfer.time)
    }

    /// Late transfers catch up in the pauses the other game leaves, and never come much closer
    /// together than it sends them, so this game keeps the time it needs between them.
    private func arrivalTime(of index: Int, now: UInt64) -> UInt64 {
        let time = max(now, expectedTime(of: index))
        guard index > arrivals.base, index - 1 < arrivalTimes.count else { return time }
        var gap = UInt64.max
        for later in stride(from: index, to: max(arrivals.base, index - 16), by: -1) {
            let times = (arrivals[later - 1].transfer.time, arrivals[later].transfer.time)
            gap = min(gap, times.1 > times.0 ? times.1 - times.0 : 0)
        }
        // Slightly closer, or evenly spaced ones would stay late for good.
        return max(time, arrivalTimes[index - 1] + gap - gap / 16)
    }

    /// Transfers have to arrive a frame's length after they started, plus the longest delay lately,
    /// to keep the spacing the other game gave them.
    private func adjustClock(_ packet: RemoteCablePacket) {
        // The frames the other device waited and this one has yet to wait aren't a delay.
        let behind = Int64(max(0, packet.waits - statistics.waits))
        let frame = Int64(core.linkCyclesPerFrame)
        let needed = Int64(core.linkTime) - Int64(packet.time) + frame - behind * frame
        guard let offset = clockOffset, needed <= offset else {
            clockOffset = needed
            spareTime = []
            return
        }
        spareTime.append(offset - needed)
        if spareTime.count > 120 { spareTime.removeFirst() }
        if spareTime.count == 120, let spare = spareTime.min(), spare > 0 {
            let step = min(spare, max(frame / 50, spare / 30))
            clockOffset = offset - step
            for index in spareTime.indices { spareTime[index] -= step }
        }
    }

    // MARK: Agreement

    /// The next step of this run after a point in it, and whether it agrees with what was received.
    private func step(after at: Position) -> (next: Position, agrees: Bool)? {
        if at.own < position.own, started[at.own].received == at.others {
            // An answer to a word that has changed since says nothing about the new one.
            let known = min(answers.count, changes.map(\.from.own).min() ?? .max)
            let agrees = at.own < known && used[at.own] == answers[at.own]
            return (Position(own: at.own + 1, others: at.others), agrees)
        }
        guard at.others < position.others else { return nil }
        let agrees = at.others < arrivals.count && taken[at.others] == arrivals[at.others].transfer.value
        return (Position(own: at.own, others: at.others + 1), agrees)
    }

    private var agreed: Position {
        var at = settled
        while let step = step(after: at), step.agrees { at = step.next }
        return at
    }

    /// Both runs are settled up to a point that each has passed in agreement with what the other sent,
    /// since the first word to differ after that would need one before it to differ.
    private func settle() {
        // The other device's view, turned around, as far as it has seen what was changed.
        let own = min(latest.agreed.others, changes.map(\.from.own).min() ?? .max)
        let others = min(latest.agreed.own, changes.map(\.from.others).min() ?? .max)
        var at = settled, point = settled
        while let step = step(after: at), step.agrees, step.next.own <= own, step.next.others <= others {
            at = step.next
            let isAfterLast = at.others <= arrivals.base || arrivals[at.others - 1].received <= at.own
            let isBeforeNext = at.others >= arrivals.count || arrivals[at.others].received >= at.own
            if isAfterLast, isBeforeNext { point = at }
        }
        // While both games keep starting transfers, a word is always on its way and there is no such
        // point. Then the oldest frame settles once both have agreed on all of its words.
        if frames.count >= longestRewind {
            let end = frames[1].position
            if end.own <= at.own, end.others <= at.others, end.own > point.own || end.others > point.others { point = end }
        }
        for index in settled.own..<point.own {
            echoes.add(started[index].transfer.value, answers[index], at: slot(of: index, in: started))
        }
        for index in settled.others..<point.others {
            echoes.add(replies[index], arrivals[index].transfer.value, at: slot(of: index, in: arrivals))
        }
        settled = point
        // The other device could still change what it started after this.
        let sure = min(
            toOwnTime(latest.agreedTime),
            changes.map(\.from).map { from in
                from.own < position.own ? started[from.own].transfer.time
                    : from.others < arrivalTimes.count ? arrivalTimes[from.others] : .max
            }.min() ?? .max
        )
        while let first = frames.first {
            let end = frames.count > 1 ? frames[1].position : position
            guard end.own <= settled.own, end.others <= settled.others else { break }
            guard (frames.count > 1 ? frames[1].time : core.linkTime) <= sure else { break }
            settledMode = first.mode
            spareSnapshots.append(first.snapshot)
            frames.removeFirst()
        }
        // Guesses still look back this far.
        started.forget(before: min(settled.own, sentTransfers) - 512)
        used.forget(before: settled.own - 512)
        answers.forget(before: settled.own - 512)
        arrivals.forget(before: settled.others - 512)
        taken.forget(before: settled.others - 512)
        arrivalTimes.forget(before: settled.others - 512)
        replies.forget(before: min(settled.others, sentReplies) - 512)
    }

    private func makePacket() -> RemoteCablePacket {
        sentReplies = min(sentReplies, position.others)
        let agreed = agreed
        agreedTo = Position(own: max(agreedTo.own, agreed.own), others: max(agreedTo.others, agreed.others))
        let doubtful = agreed == position
            ? nil : frames.last { $0.position.own <= agreed.own && $0.position.others <= agreed.others }
        let packet = RemoteCablePacket(
            revision: revision, heard: latest.revision,
            firstTransfer: sentTransfers, transfers: started[from: sentTransfers, to: started.count],
            firstAnswer: sentReplies, answers: replies[from: sentReplies, to: position.others],
            agreed: agreed, time: core.linkTime, agreedTime: doubtful?.time ?? core.linkTime, waits: statistics.waits, mode: settledMode
        )
        sentTransfers = started.count
        sentReplies = position.others
        return packet
    }
}

/// Finds the places in a burst of transfers where both consoles always send the same word, such as a
/// checksum of the burst before. That word is known before the other device sends it.
private struct EchoFinder {
    private var scores: [Int] = Array(repeating: 0, count: 32)
    private var last: [UInt32] = Array(repeating: 0, count: 32)

    mutating func add(_ own: UInt32, _ other: UInt32, at slot: Int?) {
        guard let slot else { return }
        if own != other {
            scores[slot] = 0
        } else if own != last[slot] {
            // A word that stays the same is no evidence.
            scores[slot] += 1
        }
        last[slot] = own
    }

    func isEcho(at slot: Int?) -> Bool {
        slot.map { scores[$0] >= 3 } ?? false
    }
}

/// A list that keeps its numbering when its oldest entries are dropped.
private struct History<Element> {
    private(set) var base = 0
    private var elements: [Element] = []

    var count: Int { base + elements.count }
    subscript(index: Int) -> Element {
        get { elements[index - base] }
        set { elements[index - base] = newValue }
    }
    subscript(from first: Int, to end: Int) -> [Element] { Array(elements[(first - base)..<max(first - base, end - base)]) }

    mutating func append(_ element: Element) { elements.append(element) }
    mutating func replace(from index: Int, with more: [Element]) {
        guard index >= base, index <= count else { return }
        elements.replaceSubrange((index - base)..., with: more)
    }
    mutating func removeAll(from index: Int) {
        if index < count { elements.removeSubrange(max(0, index - base)...) }
    }
    mutating func forget(before index: Int) {
        // In batches, since this moves everything after them.
        guard index - base >= 1024 else { return }
        elements.removeFirst(min(index - base, elements.count))
        base = index
    }
}
