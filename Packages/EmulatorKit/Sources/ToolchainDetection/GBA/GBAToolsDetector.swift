import EmulatorDomain
import Foundation

/// The SDKs, compilers, engines and libraries Game Boy Advance games are built with, by the startup
/// code, library functions and texts they leave in a ROM.
public struct GBAToolsDetector: ToolchainDetector {
    public static let identifier = "gba-tools"
    /// Bump when what it recognizes changes.
    public static let version = "1"

    public init() {}

    public var identifier: String { Self.identifier }

    public func supports(_ system: GameSystem) -> Bool { system == .gameBoyAdvance }

    public func detect(image: Data) -> ToolchainDetectionReport {
        let image = Data(image)
        let (found, start) = image.withUnsafeBytes { (Self.matcher.firstOffsets(in: $0), Self.startupOffset(in: $0)) }

        var evidence: [Tool: [ToolchainEvidence]] = [:], versions: [Tool: String] = [:]
        if let start, let startup = GBAToolSignatures.startups.first(where: { Self.matches($0.bytes, image, at: start) }) {
            evidence[startup.tool] = [ToolchainEvidence(signature: "startup code", offset: start)]
        }
        for (mark, offset) in zip(GBAToolSignatures.marks, found) {
            guard let offset else { continue }
            let version = Self.version(mark.version, image, after: offset + mark.bytes.count, before: offset)
            if mark.needsVersion, version == nil { continue }
            evidence[mark.tool, default: []].append(ToolchainEvidence(signature: mark.label, offset: offset))
            if let version, versions[mark.tool] == nil { versions[mark.tool] = version }
        }
        // Homebrew copies the text of Nintendo's save and clock libraries so that emulators and
        // flash cartridges pick the right hardware, so it says something only beside the SDK.
        if evidence[.nintendoSDK] == nil {
            for tool in Tool.allCases where tool.isCopiedByHomebrew { evidence[tool] = nil }
        }
        let components = Tool.allCases.compactMap { tool in
            evidence[tool].map {
                DetectedToolchainComponent(kind: tool.kind, name: tool.rawValue, version: versions[tool], evidence: $0)
            }
        }
        return ToolchainDetectionReport(
            detector: Self.identifier, detectorVersion: Self.version, corpusRevision: Self.version, components: components
        )
    }

    enum Tool: String, CaseIterable {
        case butano = "Butano"
        case agb
        case gbaCrate = "gba crate"
        case zigGBA = "ZigGBA"
        case pocketNES = "PocketNES"
        case goombaColor = "Goomba Color"
        case nintendoSDK = "Nintendo SDK"
        case devkitARM
        case gcc = "GCC"
        case rust = "Rust"
        case nim = "Nim"
        case nintendoEEPROM = "Nintendo EEPROM library"
        case nintendoFlash = "Nintendo Flash library"
        case nintendoSRAM = "Nintendo SRAM library"
        case nintendoClock = "Nintendo clock library"
        case nintendoLinkCable = "Nintendo Link Cable library"
        case nintendoWireless = "Nintendo Wireless Adapter library"
        case libtonc
        case libgba
        case libugba
        case libseven
        case linkConnection = "gba-link-connection"
        case gbfs = "GBFS"

        var kind: ToolchainComponentKind {
            switch self {
            case .butano, .agb, .gbaCrate, .zigGBA, .pocketNES, .goombaColor: .engine
            case .nintendoSDK, .devkitARM, .gcc, .rust, .nim: .toolchain
            default: .library
            }
        }

        var isCopiedByHomebrew: Bool {
            switch self {
            case .nintendoEEPROM, .nintendoFlash, .nintendoSRAM, .nintendoClock: true
            default: false
            }
        }
    }

    /// Where a mark's version is written.
    enum VersionPlace {
        case none
        /// Digits right after the mark, as in "FLASH1M_V103", shown as "V103".
        case digits
        /// A dotted version right after the mark, then this text, as in "/agb-0.25.0/src/".
        case dotted(then: String)
        /// A dotted version right before the mark, as in "21.11.0 DKA".
        case dottedBefore
    }

    private static let matcher = BytePatternMatcher(GBAToolSignatures.marks.map(\.bytes))

    /// The first instruction that isn't a jump, following the jumps a ROM starts with past its header.
    private static func startupOffset(in image: UnsafeRawBufferPointer) -> Int? {
        var offset = 0
        for _ in 0..<3 {
            guard offset >= 0, offset + 4 <= image.count else { return nil }
            let instruction = UInt32(littleEndian: image.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            guard instruction >> 24 == 0xea else { return offset }
            offset += 8 + Int(Int32(bitPattern: instruction << 8) >> 6)
        }
        return nil
    }

    private static func matches(_ bytes: [UInt8?], _ image: Data, at start: Int) -> Bool {
        guard start + bytes.count <= image.count else { return false }
        return zip(bytes, image[start...]).allSatisfy { $0 == nil || $0 == $1 }
    }

    private static func version(_ place: VersionPlace, _ image: Data, after end: Int, before start: Int) -> String? {
        func text(_ bytes: some Sequence<UInt8>) -> String { String(decoding: Array(bytes), as: UTF8.self) }
        func isDotted(_ byte: UInt8) -> Bool { byte == UInt8(ascii: ".") || (0x30...0x39).contains(byte) }
        func dotted(_ version: String) -> String? {
            let parts = version.split(separator: ".", omittingEmptySubsequences: false)
            return parts.count >= 2 && parts.allSatisfy { !$0.isEmpty } ? version : nil
        }
        switch place {
        case .none: return nil
        case .digits:
            let digits = text(image[end...].prefix(8).prefix { (0x30...0x39).contains($0) })
            return digits.count >= 3 ? "V\(digits)" : nil
        case .dotted(let next):
            let version = text(image[end...].prefix(16).prefix(while: isDotted))
            return image[(end + version.utf8.count)...].starts(with: next.utf8) ? dotted(version) : nil
        case .dottedBefore:
            return dotted(text(image[..<start].suffix(16).reversed().prefix(while: isDotted).reversed()))
        }
    }
}
