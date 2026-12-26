import EmulatorApplication
import Foundation

public struct UPSPatchApplier: Sendable {
    public init() {}

    /// With `ignoringBaseMismatch`, the source size and CRC and the resulting target CRC are not
    /// enforced, since a different base cannot produce the recorded target. The patch CRC is.
    /// The target size comes from the patch, so `resultLimit` caps it before anything is allocated.
    public func apply(patch: Data, to source: Data, ignoringBaseMismatch: Bool = false,
                      resultLimit: ImportSizeLimit = .rom) throws -> Data {
        let file = try ChecksummedPatch(patch, signature: ChecksummedPatch.ups)
        guard file.targetSize <= resultLimit.bytes else { throw PatchError.targetTooLarge(file.targetSize) }
        if !ignoringBaseMismatch { try file.checkSource(source) }

        // Bytes the source doesn't have count as zero.
        var output = [UInt8](source.prefix(file.targetSize))
        output.append(contentsOf: repeatElement(0, count: file.targetSize - output.count))

        // Each block skips some bytes, then changes bytes until a zero, which stands for one more
        // unchanged byte.
        var reader = file.body
        var offset = 0
        while reader.index < reader.limit {
            let moved = offset.addingReportingOverflow(try reader.readInt())
            guard !moved.overflow else { throw PatchError.malformedPatch }
            offset = moved.partialValue
            while true {
                let difference = try reader.readByte()
                // A patch that shortens the source also covers the bytes it removes.
                if offset < output.count { output[offset] ^= difference }
                guard offset < Int.max else { throw PatchError.malformedPatch }
                offset += 1
                if difference == 0 { break }
            }
        }

        let result = Data(output)
        if !ignoringBaseMismatch { try file.checkTarget(result) }
        return result
    }
}
