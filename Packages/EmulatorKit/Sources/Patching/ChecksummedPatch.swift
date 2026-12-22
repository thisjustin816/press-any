import Foundation

/// What BPS and UPS files have in common: a signature, the source and target sizes, a body, and
/// then the CRC32s of the source, the target and the patch itself.
struct ChecksummedPatch {
    static let bps = Data("BPS1".utf8)
    static let ups = Data("UPS1".utf8)

    let sourceSize: Int
    let targetSize: Int
    let sourceCRC32: UInt32
    let targetCRC32: UInt32
    /// Placed after the sizes, and stopping before the CRC32s.
    let body: PatchReader
    var bodyEnd: Int { body.limit }

    /// Refuses a patch whose own CRC32 doesn't match.
    init(_ patch: Data, signature: Data) throws {
        // Offsets below count from zero, which a slice of a larger Data does not start at.
        let bytes = [UInt8](patch)
        guard bytes.count >= 16, bytes.starts(with: signature) else { throw PatchError.malformedPatch }
        func littleEndianUInt32(at offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
        }
        let trailerStart = bytes.count - 12
        let expected = littleEndianUInt32(at: trailerStart + 8)
        let actual = CRC32.checksum(patch.dropLast(4))
        guard actual == expected else { throw PatchError.patchCRC32Mismatch(expected: expected, actual: actual) }

        var reader = PatchReader(data: bytes, limit: trailerStart, index: signature.count)
        sourceSize = try reader.readInt()
        targetSize = try reader.readInt()
        sourceCRC32 = littleEndianUInt32(at: trailerStart)
        targetCRC32 = littleEndianUInt32(at: trailerStart + 4)
        body = reader
    }

    func checkSource(_ source: Data) throws {
        let actual = CRC32.checksum(source)
        guard sourceSize == source.count, actual == sourceCRC32 else {
            throw PatchError.sourceMismatch(
                expectedSize: sourceSize, actualSize: source.count, expectedCRC32: sourceCRC32, actualCRC32: actual
            )
        }
    }

    func checkTarget(_ target: Data) throws {
        let actual = CRC32.checksum(target)
        guard actual == targetCRC32 else {
            throw PatchError.targetCRC32Mismatch(expected: targetCRC32, actual: actual)
        }
    }
}

/// Reads the variable-length numbers BPS and UPS share.
struct PatchReader {
    let data: [UInt8]
    let limit: Int
    var index: Int

    mutating func readByte() throws -> UInt8 {
        guard index < limit else { throw PatchError.malformedPatch }
        defer { index += 1 }
        return data[index]
    }

    mutating func readNumber() throws -> UInt64 {
        var value: UInt64 = 0
        var shift: UInt64 = 1
        while true {
            let byte = try readByte()
            let product = UInt64(byte & 0x7f).multipliedReportingOverflow(by: shift)
            guard !product.overflow else { throw PatchError.malformedPatch }
            let sum = value.addingReportingOverflow(product.partialValue)
            guard !sum.overflow else { throw PatchError.malformedPatch }
            value = sum.partialValue
            if byte & 0x80 != 0 { return value }

            let shifted = shift << 7
            guard shifted > shift else { throw PatchError.malformedPatch }
            shift = shifted
            let adjusted = value.addingReportingOverflow(shift)
            guard !adjusted.overflow else { throw PatchError.malformedPatch }
            value = adjusted.partialValue
        }
    }

    mutating func readInt() throws -> Int {
        let value = try readNumber()
        guard value <= UInt64(Int.max) else { throw PatchError.malformedPatch }
        return Int(value)
    }

    mutating func readSignedNumber() throws -> Int64 {
        let value = try readNumber()
        guard value >> 1 <= UInt64(Int64.max) else { throw PatchError.malformedPatch }
        let magnitude = Int64(value >> 1)
        return value & 1 == 0 ? magnitude : -magnitude
    }
}
