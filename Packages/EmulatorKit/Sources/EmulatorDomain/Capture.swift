import Foundation

/// What a Captures item holds.
public enum CaptureKind: String, Codable, CaseIterable, Sendable {
    /// Paper from the Game Boy Printer, stored as the printer's own rows.
    case print
    /// Gameplay stored as the core's own frames, audio and buttons, in the gameplay recording format.
    case recording
    /// A frame of the game's picture at its native size, stored as a PNG.
    case screenshot

    /// The file extension the item's managed file takes.
    public var fileExtension: String {
        switch self {
        case .print: "print"
        case .recording: "recording"
        case .screenshot: "png"
        }
    }

    /// What one item is called, capitalized for a title.
    public var displayName: String {
        switch self {
        case .print: "Print"
        case .recording: "Recording"
        case .screenshot: "Screenshot"
        }
    }

    /// What several items are called, capitalized for a title.
    public var pluralDisplayName: String {
        switch self {
        case .print: "Prints"
        case .recording: "Recordings"
        case .screenshot: "Screenshots"
        }
    }

    /// Whether the Game's Captures keep a limited number of this kind, the Keep Prints setting,
    /// counted across every kind it applies to. Only the player deletes the others.
    public var countsTowardKeptCaptures: Bool {
        switch self {
        case .print, .screenshot: true
        case .recording: false
        }
    }
}

/// A print, recording or screenshot kept in its Game's Captures. It belongs to the Game: the Build and Save
/// Profile it was made with are kept for filtering, and either may since have been deleted. Its
/// managed file, which `assetID` names, holds what the game produced rather than a rendered image
/// or movie, so the look is chosen when it is exported. A screenshot is the frame itself.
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
