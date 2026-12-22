import EmulatorDomain
import Foundation

/// The sound drivers of Game Boy Advance games that mark their own code or data with a name.
/// Both marks lie on a word boundary, where the driver reads them.
public struct GBASoundDriverDetector: ToolchainDetector {
    public static let identifier = "gba-sound-drivers"
    /// Bump when what it recognizes changes.
    public static let version = "1"

    public init() {}

    public var identifier: String { Self.identifier }

    public func supports(_ system: GameSystem) -> Bool { system == .gameBoyAdvance }

    public func detect(image: Data) -> ToolchainDetectionReport {
        // Nintendo's MusicPlayer2000 keeps "Smsh" in its working memory while it is ready, and most
        // of its functions check for that word, so each carries a copy.
        let musicPlayer = Self.word("Smsh")
        // A Maxmod soundbank starts with its counts and then this name.
        let maxmodStart = Self.word("*max"), maxmodEnd = Self.word("mod*")
        var musicPlayerOffsets: [Int] = [], maxmodOffset: Int?
        image.withUnsafeBytes { bytes in
            for offset in stride(from: 0, to: bytes.count - 3, by: 4) {
                let word = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                if word == musicPlayer {
                    if musicPlayerOffsets.count < 2 { musicPlayerOffsets.append(offset) }
                } else if word == maxmodStart, maxmodOffset == nil, offset + 8 <= bytes.count,
                          UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)) == maxmodEnd {
                    maxmodOffset = offset
                }
            }
        }

        var components: [DetectedToolchainComponent] = []
        // Four bytes can turn up once by chance in a large ROM.
        if musicPlayerOffsets.count == 2 {
            components.append(DetectedToolchainComponent(
                kind: .musicDriver, name: "MusicPlayer2000", version: nil,
                evidence: musicPlayerOffsets.map { ToolchainEvidence(signature: "Smsh", offset: $0) }
            ))
        }
        if let maxmodOffset {
            components.append(DetectedToolchainComponent(
                kind: .musicDriver, name: "Maxmod", version: nil,
                evidence: [ToolchainEvidence(signature: "*maxmod*", offset: maxmodOffset)]
            ))
        }
        return ToolchainDetectionReport(
            detector: Self.identifier, detectorVersion: Self.version, corpusRevision: Self.version, components: components
        )
    }

    private static func word(_ text: String) -> UInt32 {
        text.utf8.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}
