import EmulatorDomain
import Foundation

/// Finds the Builds a BPS or UPS patch was made for: those whose image has the size and CRC32 the patch
/// records. Only images of that size are read. An IPS patch records neither, so it matches nothing.
public enum PatchBaseMatcher {
    /// The size and CRC32 of the ROM a patch was made for. Nil when the data isn't an intact BPS or
    /// UPS patch.
    public static func expectedSource(of patch: Data) -> (size: Int, crc32: UInt32)? {
        for signature in [ChecksummedPatch.bps, ChecksummedPatch.ups] {
            if let file = try? ChecksummedPatch(patch, signature: signature) { return (file.sourceSize, file.sourceCRC32) }
        }
        return nil
    }

    public static func builds(
        matchingPatch patch: Data,
        among candidates: [(build: Build, byteLength: Int64)],
        image: (Build) throws -> Data
    ) -> [Build] {
        guard let source = expectedSource(of: patch) else { return [] }
        return candidates.filter { $0.byteLength == Int64(source.size) }.compactMap { candidate in
            guard let data = try? image(candidate.build), CRC32.checksum(data) == source.crc32 else { return nil }
            return candidate.build
        }
    }
}
