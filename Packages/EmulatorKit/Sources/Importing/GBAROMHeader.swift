import Foundation

public enum GBAROMHeaderError: Error, Equatable, LocalizedError {
    case notAGame

    public var errorDescription: String? { "This file isn’t a Game Boy Advance game." }
}

public enum GBAROMHeader {
    /// The filename extension Game Boy Advance games use.
    public static let fileExtension = "gba"

    /// Whether `url` names a Game Boy Advance game. The name decides, because a Game Boy image has
    /// code or data where a Game Boy Advance header sits.
    public static func isNamedAsGame(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == fileExtension
    }

    /// Checks for the header's one fixed byte. Homebrew often leaves the logo and checksum out.
    public static func validate(_ rom: Data) throws {
        guard rom.count >= 0xC0, rom[rom.startIndex + 0xB2] == 0x96 else { throw GBAROMHeaderError.notAGame }
    }
}
