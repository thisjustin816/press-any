/// Finds many byte patterns, some with bytes that can be anything, in one pass over an image.
struct BytePatternMatcher {
    private struct Pattern {
        let bytes: [UInt8?]
        /// Where in the pattern the pair of known bytes is that `candidates` finds it by.
        let anchor: Int
    }

    private let patterns: [Pattern]
    /// One more than the index in `buckets` of the patterns a pair of bytes may start, or 0.
    private let candidates: [UInt8]
    private let buckets: [[Int]]

    /// Every pattern needs two known bytes in a row.
    init(_ patterns: [[UInt8?]]) {
        self.patterns = patterns.map { bytes in
            let pairs = bytes.indices.dropLast().filter { bytes[$0] != nil && bytes[$0 + 1] != nil }
            precondition(!pairs.isEmpty, "a pattern without two known bytes in a row")
            // Runs of 00 and FF fill large parts of a ROM.
            let common: Set<UInt8?> = [0, 0xff]
            let rare = pairs.first { !common.contains(bytes[$0]) && !common.contains(bytes[$0 + 1]) }
            return Pattern(bytes: bytes, anchor: rare ?? pairs[0])
        }
        var candidates = [UInt8](repeating: 0, count: 1 << 16), buckets: [[Int]] = []
        for (index, pattern) in self.patterns.enumerated() {
            let pair = Self.pair(pattern.bytes[pattern.anchor] ?? 0, pattern.bytes[pattern.anchor + 1] ?? 0)
            if candidates[pair] == 0 {
                buckets.append([])
                candidates[pair] = UInt8(buckets.count)
            }
            buckets[Int(candidates[pair]) - 1].append(index)
        }
        self.candidates = candidates
        self.buckets = buckets
    }

    /// Where each pattern first occurs, or nil.
    func firstOffsets(in image: UnsafeRawBufferPointer) -> [Int?] {
        var found = [Int?](repeating: nil, count: patterns.count)
        guard image.count > 1 else { return found }
        candidates.withUnsafeBufferPointer { candidates in
            var pair = Int(image[0])
            for position in 1..<image.count {
                pair = (pair << 8 | Int(image[position])) & 0xffff
                let bucket = Int(candidates[pair])
                if bucket == 0 { continue }
                for index in buckets[bucket - 1] where found[index] == nil {
                    let start = position - 1 - patterns[index].anchor
                    if matches(patterns[index].bytes, image, at: start) { found[index] = start }
                }
            }
        }
        return found
    }

    private func matches(_ bytes: [UInt8?], _ image: UnsafeRawBufferPointer, at start: Int) -> Bool {
        guard start >= 0, start + bytes.count <= image.count else { return false }
        for (index, byte) in bytes.enumerated() {
            if let byte, image[start + index] != byte { return false }
        }
        return true
    }

    private static func pair(_ first: UInt8, _ second: UInt8) -> Int { Int(first) << 8 | Int(second) }
}
