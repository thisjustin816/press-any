import Foundation

public enum GBAROMHeaderError: Error, Equatable, LocalizedError {
    case notAGame

    public var errorDescription: String? { "This file isn’t a Game Boy Advance game." }
}

public struct GBAROMHeader: Equatable, Sendable {
    /// The filename extension Game Boy Advance games use.
    public static let fileExtension = "gba"

    public let title: String
    /// Four letters that identify a published game, such as "AGBE". Homebrew often leaves it blank.
    public let gameCode: String
    public let makerCode: String
    public let revisionNumber: UInt8
    public let headerChecksum: UInt8
    public let headerChecksumValid: Bool

    /// Whether `url` names a Game Boy Advance game. The name decides, because a Game Boy image has
    /// code or data where a Game Boy Advance header sits.
    public static func isNamedAsGame(_ url: URL) -> Bool { isNamedAsGame(url.lastPathComponent) }

    public static func isNamedAsGame(_ filename: String) -> Bool {
        (filename as NSString).pathExtension.lowercased() == fileExtension
    }

    /// Fails without the header's one fixed byte. Homebrew often leaves the logo and checksum out.
    public init(_ rom: Data) throws {
        // Offsets count from the image's first byte, which is not index 0 when it is a slice.
        func byte(_ offset: Int) -> UInt8 { rom[rom.startIndex + offset] }
        func text(_ offsets: Range<Int>) -> String {
            String(bytes: offsets.map(byte).prefix { $0 != 0 }, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        guard rom.count >= 0xC0, byte(0xB2) == 0x96 else { throw GBAROMHeaderError.notAGame }
        title = text(0xA0..<0xAC)
        gameCode = text(0xAC..<0xB0)
        makerCode = text(0xB0..<0xB2)
        revisionNumber = byte(0xBC)
        headerChecksum = byte(0xBD)
        let computed = (0xA0...0xBC).reduce(UInt8(0)) { $0 &- byte($1) } &- 0x19
        headerChecksumValid = headerChecksum == computed
    }
}
