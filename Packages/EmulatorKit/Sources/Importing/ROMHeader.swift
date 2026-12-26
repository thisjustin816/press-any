import EmulatorDomain
import Foundation

/// The header of an image for any system the library holds.
public enum ROMHeader: Equatable, Sendable {
    case gameBoy(GBROMHeader)
    case gameBoyAdvance(GBAROMHeader)

    /// The filename says whether the image is a Game Boy Advance game
    /// (`GBAROMHeader.isNamedAsGame(_:)`). A Game Boy header says which Game Boy it is for.
    public init(_ rom: Data, isGameBoyAdvance: Bool) throws {
        self = isGameBoyAdvance
            ? .gameBoyAdvance(try GBAROMHeader(rom))
            : .gameBoy(try GBROMHeaderParser.parse(rom))
    }

    public var title: String {
        switch self {
        case .gameBoy(let header): header.title
        case .gameBoyAdvance(let header): header.title
        }
    }

    public var system: GameSystem {
        switch self {
        case .gameBoy(let header): header.system
        case .gameBoyAdvance: .gameBoyAdvance
        }
    }

    public var revisionNumber: UInt8 {
        switch self {
        case .gameBoy(let header): header.revisionNumber
        case .gameBoyAdvance(let header): header.revisionNumber
        }
    }

    public var headerChecksumValid: Bool {
        switch self {
        case .gameBoy(let header): header.headerChecksumValid
        case .gameBoyAdvance(let header): header.headerChecksumValid
        }
    }
}
