import EmulatorDomain
import Foundation

/// The sound drivers of Game Boy Advance games: Nintendo's MusicPlayer2000 and Maxmod by the marks in
/// their own code and data, and others by `GBASoundDriverSignatures`.
public struct GBASoundDriverDetector: ToolchainDetector {
    public static let identifier = "gba-sound-drivers"
    /// Bump when what it recognizes changes.
    public static let version = "2"

    public init() {}

    public var identifier: String { Self.identifier }

    public func supports(_ system: GameSystem) -> Bool { system == .gameBoyAdvance }

    public func detect(image: Data) -> ToolchainDetectionReport {
        let found = image.withUnsafeBytes { Self.matcher.firstOffsets(in: $0) }
        var components: [DetectedToolchainComponent] = []

        // Nintendo's MusicPlayer2000 keeps "Smsh" in its working memory while it is ready, and most
        // of its functions check for that word, so each carries a copy, on a word boundary. Four
        // bytes can turn up once by chance in a large ROM.
        let marks = image.withUnsafeBytes { Self.musicPlayerMarks(in: $0) }
        if marks.count == 2 { components.append(Self.driver("MusicPlayer2000", marks)) }

        var evidence: [String: [ToolchainEvidence]] = [:]
        for (signature, offset) in zip(Self.signatures, found) {
            guard let offset else { continue }
            evidence[signature.name, default: []].append(ToolchainEvidence(signature: signature.label, offset: offset))
        }
        for name in Self.toolNames {
            guard let matches = evidence[name] else { continue }
            components.append(Self.driver(name, matches, version: name == Self.gax ? Self.gaxVersion(image, matches) : nil))
        }
        // A studio's driver is known by less, so it is named only when nothing else explains the
        // game's sound and no second studio matches.
        if components.isEmpty {
            let studios = Self.studioNames.filter { evidence[$0] != nil }
            if studios.count == 1, let name = studios.first, let matches = evidence[name] {
                components.append(Self.driver(name, matches))
            }
        }
        return ToolchainDetectionReport(
            detector: Self.identifier, detectorVersion: Self.version,
            corpusRevision: "vgmid-\(GBASoundDriverSignatures.vgmidRevision)", components: components
        )
    }

    private struct Signature {
        let name: String
        /// How the report names the match: the text, or the signature's first bytes.
        let label: String
        /// Nil matches any byte.
        let bytes: [UInt8?]

        init(name: String, text: String) {
            self.name = name
            label = text.trimmingCharacters(in: .whitespaces)
            bytes = Array(text.utf8)
        }

        init(name: String, hex: String) {
            self.name = name
            let parts = hex.split(whereSeparator: \.isWhitespace)
            label = parts.prefix(8).joined(separator: " ")
            bytes = parts.map { UInt8($0, radix: 16) }
        }
    }

    private static let gax = "GAX Sound Engine"
    private static let toolSignatures = [
        // A Maxmod soundbank starts with its counts and then this name.
        Signature(name: "Maxmod", text: "*maxmod*"),
    ] + GBASoundDriverSignatures.texts.map { Signature(name: $0.name, text: $0.text) }
        + GBASoundDriverSignatures.tools.map { Signature(name: $0.name, hex: $0.bytes) }
    private static let studioSignatures = GBASoundDriverSignatures.studios.map { Signature(name: $0.name, hex: $0.bytes) }
    private static let signatures = toolSignatures + studioSignatures
    private static let toolNames = unique(toolSignatures.map(\.name))
    private static let studioNames = unique(studioSignatures.map(\.name))
    private static let matcher = BytePatternMatcher(signatures.map(\.bytes))

    private static func unique(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }
    }

    private static func driver(
        _ name: String, _ evidence: [ToolchainEvidence], version: String? = nil
    ) -> DetectedToolchainComponent {
        DetectedToolchainComponent(kind: .musicDriver, name: name, version: version, evidence: evidence)
    }

    private static func musicPlayerMarks(in bytes: UnsafeRawBufferPointer) -> [ToolchainEvidence] {
        let mark = "Smsh"
        let word = mark.utf8.reversed().reduce(0) { $0 << 8 | UInt32($1) }
        var offsets: [Int] = []
        for offset in stride(from: 0, to: bytes.count - 3, by: 4) where offsets.count < 2 {
            if UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) == word {
                offsets.append(offset)
            }
        }
        return offsets.map { ToolchainEvidence(signature: mark, offset: $0) }
    }

    /// The version after the driver's name, as in "GAX Sound Engine 3.03A-NJ (Mar  5 2003)".
    private static func gaxVersion(_ image: Data, _ evidence: [ToolchainEvidence]) -> String? {
        guard let match = evidence.first(where: { $0.signature == gax }) else { return nil }
        let text = image.dropFirst(match.offset + gax.utf8.count + 1).prefix(16)
            .prefix { $0 > 0x20 && $0 < 0x7f }
        let version = String(decoding: text.first == UInt8(ascii: "v") ? text.dropFirst() : text, as: UTF8.self)
        return version.first?.isNumber == true && version.contains(".") ? version : nil
    }
}
