import EmulatorApplication
import Foundation

public struct BPSPatchApplier: Sendable {
    public init() {}

    /// With `ignoringBaseMismatch`, the source size and CRC and the resulting target CRC are not
    /// enforced, since a different base cannot produce the recorded target. The patch CRC is.
    /// The target size comes from the patch, so `resultLimit` caps it before anything is allocated.
    public func apply(patch: Data, to source: Data, ignoringBaseMismatch: Bool = false,
                      resultLimit: ImportSizeLimit = .rom) throws -> Data {
        let file = try ChecksummedPatch(patch, signature: ChecksummedPatch.bps)
        let trailerStart = file.bodyEnd
        let targetSize = file.targetSize
        var reader = file.body
        let metadataSize = try reader.readInt()

        guard targetSize <= resultLimit.bytes else { throw PatchError.targetTooLarge(targetSize) }
        guard metadataSize <= trailerStart - reader.index else { throw PatchError.malformedPatch }
        reader.index += metadataSize

        if !ignoringBaseMismatch { try file.checkSource(source) }

        let sourceBytes = [UInt8](source)
        var output = [UInt8]()
        output.reserveCapacity(targetSize)
        var sourceRelativeOffset: Int64 = 0
        var targetRelativeOffset: Int64 = 0

        while output.count < targetSize {
            guard reader.index < trailerStart else { throw PatchError.malformedPatch }
            let encoded = try reader.readNumber()
            let mode = Int(encoded & 3)
            guard encoded <= UInt64(Int.max) else { throw PatchError.malformedPatch }
            let length = Int((encoded >> 2) + 1)
            guard length > 0, output.count + length <= targetSize else {
                throw PatchError.malformedPatch
            }

            switch mode {
            case 0:
                let sourceOffset = output.count
                guard sourceOffset >= 0, sourceOffset + length <= sourceBytes.count else {
                    throw PatchError.outOfBoundsRead
                }
                output.append(contentsOf: sourceBytes[sourceOffset..<(sourceOffset + length)])

            case 1:
                guard reader.index + length <= trailerStart else { throw PatchError.malformedPatch }
                output.append(contentsOf: reader.data[reader.index..<(reader.index + length)])
                reader.index += length

            case 2:
                let moved = sourceRelativeOffset.addingReportingOverflow(try reader.readSignedNumber())
                guard !moved.overflow, moved.partialValue >= 0 else { throw PatchError.outOfBoundsRead }
                sourceRelativeOffset = moved.partialValue
                guard sourceRelativeOffset <= Int64(sourceBytes.count) else { throw PatchError.outOfBoundsRead }
                let offset = Int(sourceRelativeOffset)
                guard length <= sourceBytes.count - offset else { throw PatchError.outOfBoundsRead }
                output.append(contentsOf: sourceBytes[offset..<(offset + length)])
                sourceRelativeOffset += Int64(length)

            case 3:
                let moved = targetRelativeOffset.addingReportingOverflow(try reader.readSignedNumber())
                guard !moved.overflow, moved.partialValue >= 0 else { throw PatchError.outOfBoundsRead }
                targetRelativeOffset = moved.partialValue
                for _ in 0..<length {
                    let offset = Int(targetRelativeOffset)
                    guard offset < output.count else { throw PatchError.outOfBoundsRead }
                    output.append(output[offset])
                    targetRelativeOffset += 1
                }

            default:
                throw PatchError.malformedPatch
            }
        }

        guard output.count == targetSize else {
            throw PatchError.targetSizeMismatch(expected: targetSize, actual: output.count)
        }

        let result = Data(output)
        if !ignoringBaseMismatch { try file.checkTarget(result) }
        return result
    }
}
