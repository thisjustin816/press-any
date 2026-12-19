import Foundation

/// What a Captures item holds.
public enum CaptureKind: String, Codable, CaseIterable, Sendable {
    /// Paper from the Game Boy Printer, stored as the printer's own rows.
    case print
    /// Gameplay stored as the core's own frames, audio and buttons, in the gameplay recording format.
    case recording

    /// The file extension the item's managed file takes.
    public var fileExtension: String {
        switch self {
        case .print: "print"
        case .recording: "recording"
        }
    }

    /// What one item is called, capitalized for a title.
    public var displayName: String {
        switch self {
        case .print: "Print"
        case .recording: "Recording"
        }
    }

    /// What several items are called, capitalized for a title.
    public var pluralDisplayName: String {
        switch self {
        case .print: "Prints"
        case .recording: "Recordings"
        }
    }
}

/// A print or recording kept in its Game's Captures. It belongs to the Game: the Build and Save
/// Profile it was made with are kept for filtering, and either may since have been deleted. Its
/// managed file, which `assetID` names, holds what the game produced rather than a rendered image
/// or movie, so the look is chosen when it is exported.
public struct Capture: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let gameID: UUID
    public let buildID: UUID?
    public let saveProfileID: UUID?
    public let kind: CaptureKind
    public let assetID: UUID
    public var isPinned: Bool
    public let createdAt: Date
    /// Changes when a print that leaves its paper attached gets more paper.
    public var modifiedAt: Date

    public init(
        id: UUID,
        gameID: UUID,
        buildID: UUID?,
        saveProfileID: UUID?,
        kind: CaptureKind,
        assetID: UUID,
        isPinned: Bool = false,
        createdAt: Date,
        modifiedAt: Date
    ) {
        self.id = id
        self.gameID = gameID
        self.buildID = buildID
        self.saveProfileID = saveProfileID
        self.kind = kind
        self.assetID = assetID
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}
