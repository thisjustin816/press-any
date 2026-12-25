import Combine
import Foundation

/// Lets the iPhone that gets it find the one that sent it and link without another question.
struct LinkInvitation: Codable, Equatable, Sendable {
    let device: UUID
    let key: UUID
}

/// Holds an invitation a bump brought until a game that can link is on screen.
@MainActor
final class LinkInvitations: ObservableObject {
    /// An invitation older than this is from a sheet that has most likely closed.
    private static let lifetime = Duration.seconds(300)

    /// The invitation waiting for a game.
    @Published private(set) var pending: LinkInvitation?
    /// The device ID of the open Link Cable sheet, whose own invitation also comes back here.
    var ownDevice: UUID?
    private var receivedAt = ContinuousClock.now

    func receive(_ invitation: LinkInvitation) {
        receivedAt = .now
        pending = invitation
    }

    func takePending() -> LinkInvitation? {
        defer { pending = nil }
        return ContinuousClock.now - receivedAt < Self.lifetime ? pending : nil
    }

    func sheetClosed() {
        ownDevice = nil
    }
}
