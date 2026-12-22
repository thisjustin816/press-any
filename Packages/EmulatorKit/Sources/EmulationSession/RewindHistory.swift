import Foundation

/// The recent states of a running game, newest whole and each older one as what differs from the
/// one after it. Neighboring states are mostly alike, so a minute fits in a few megabytes where whole
/// states would take hundreds. Dropping the oldest is cheap, and going back rebuilds one state at a
/// time.
struct RewindHistory {
    private struct Older {
        /// Rebuilds this state from the one after it.
        let difference: Difference
        let position: UInt64
    }

    /// How much game time to keep. Zero keeps nothing.
    var capacityNanoseconds: UInt64 { didSet { trim() } }
    /// The most memory the states may take. The oldest go first.
    var memoryBudgetBytes: Int { didSet { trim() } }

    private var newest: (state: Data, position: UInt64)?
    /// Oldest first, from `first`. Dropped entries ahead of it are cleared in batches.
    private var older: [Older?] = []
    private var first = 0
    private var differenceBytes = 0

    init(capacityNanoseconds: UInt64, memoryBudgetBytes: Int) {
        self.capacityNanoseconds = capacityNanoseconds
        self.memoryBudgetBytes = memoryBudgetBytes
    }

    var newestState: Data? { newest?.state }
    var newestPosition: UInt64? { newest?.position }
    var oldestPosition: UInt64? { first < older.count ? older[first]?.position : newest?.position }
    var bytes: Int { (newest?.state.count ?? 0) + differenceBytes }
    var count: Int { newest == nil ? 0 : older.count - first + 1 }

    /// Adds the state at `position`, which is later than every state kept.
    mutating func append(_ state: Data, at position: UInt64) {
        guard capacityNanoseconds > 0 else { return }
        if let newest {
            let difference = Difference(from: state, to: newest.state)
            older.append(Older(difference: difference, position: newest.position))
            differenceBytes += difference.bytes
        }
        newest = (state, position)
        trim()
    }

    /// Forgets the newest states back to the earliest one at or after `position`, and returns that
    /// one's position, or nil when no state older than the newest qualifies.
    mutating func goBack(to position: UInt64) -> UInt64? {
        var moved: UInt64?
        while let current = newest, first < older.count, let previous = older[first...].last ?? nil,
              previous.position >= position {
            older.removeLast()
            differenceBytes -= previous.difference.bytes
            newest = (previous.difference.applied(to: current.state), previous.position)
            moved = previous.position
        }
        return moved
    }

    mutating func removeAll() {
        newest = nil
        older = []
        first = 0
        differenceBytes = 0
    }

    /// Drops the older half, for when the device runs short of memory.
    mutating func removeOlderHalf() {
        for _ in 0..<((older.count - first + 1) / 2) { removeOldest() }
    }

    private mutating func trim() {
        guard capacityNanoseconds > 0 else { return removeAll() }
        guard let newest else { return }
        // Keeps the fewest states that still reach back the whole length.
        while first < older.count {
            let next = first + 1 < older.count ? older[first + 1]?.position : newest.position
            guard bytes > memoryBudgetBytes || newest.position - (next ?? newest.position) >= capacityNanoseconds else { break }
            removeOldest()
        }
    }

    private mutating func removeOldest() {
        guard first < older.count else { return }
        differenceBytes -= older[first]?.difference.bytes ?? 0
        older[first] = nil
        first += 1
        guard first >= 256 else { return }
        older.removeFirst(first)
        first = 0
    }
}

/// What turns one state into another of the same size: runs of changed 8-byte words, each as the
/// words to skip, the words to replace and their values. A state of another size is kept whole.
private struct Difference {
    private let isWhole: Bool
    private let contents: Data
    var bytes: Int { contents.count }

    init(from base: Data, to target: Data) {
        guard base.count == target.count else {
            isWhole = true
            contents = target
            return
        }
        isWhole = false
        let words = target.count / 8
        var output = Data()
        base.withUnsafeBytes { base in
            target.withUnsafeBytes { target in
                func differs(_ word: Int) -> Bool {
                    base.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)
                        != target.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)
                }
                var word = 0
                var written = 0
                while word < words {
                    // Most of a state is unchanged, so skip it a block at a time.
                    if word + 32 <= words,
                       memcmp(base.baseAddress! + word * 8, target.baseAddress! + word * 8, 256) == 0 {
                        word += 32
                        continue
                    }
                    guard differs(word) else {
                        word += 1
                        continue
                    }
                    let start = word
                    // A lone unchanged word costs no more to repeat than to start another run.
                    while word < words, differs(word) || (word + 1 < words && differs(word + 1)) { word += 1 }
                    for value in [UInt32(start - written), UInt32(word - start)] {
                        withUnsafeBytes(of: value) { output.append(contentsOf: $0) }
                    }
                    output.append(contentsOf: target[(start * 8)..<(word * 8)])
                    written = word
                }
                output.append(contentsOf: target[(words * 8)...])
            }
        }
        contents = output
    }

    func applied(to base: Data) -> Data {
        guard !isWhole else { return contents }
        var state = base
        let tail = base.count % 8
        state.withUnsafeMutableBytes { state in
            contents.withUnsafeBytes { contents in
                var offset = 0
                var word = 0
                while offset < contents.count - tail {
                    word += Int(contents.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                    let length = Int(contents.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
                    offset += 8
                    memcpy(state.baseAddress! + word * 8, contents.baseAddress! + offset, length * 8)
                    offset += length * 8
                    word += length
                }
                if tail > 0 { memcpy(state.baseAddress! + state.count - tail, contents.baseAddress! + offset, tail) }
            }
        }
        return state
    }
}
