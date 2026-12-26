import Foundation
import GroupActivities
import LinkPresentation
import UIKit

/// Lets the iPhone that gets it find the one that sent it and link without another question.
struct LinkInvitation: Codable, Equatable, Sendable {
    let device: UUID
    let key: UUID
}

/// What bringing two iPhones together starts. SharePlay only delivers the invitation: the games
/// then talk over a connection between the iPhones, and the shared activity ends.
struct LinkCableActivity: GroupActivity {
    static let activityIdentifier = "com.thisjustin816.PressAny.link-cable"

    let invitation: LinkInvitation

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.type = .generic
        metadata.title = "Link Cable"
        metadata.subtitle = "Link your game to a friend’s"
        return metadata
    }

    /// Offers the invitation to an iPhone brought close while the responder it's set on is showing.
    @MainActor
    static func itemsConfiguration(for invitation: LinkInvitation) -> UIActivityItemsConfiguration {
        let provider = NSItemProvider()
        provider.registerGroupActivity(LinkCableActivity(invitation: invitation))
        let configuration = UIActivityItemsConfiguration(itemProviders: [provider])
        configuration.metadataProvider = { key in
            guard key == .linkPresentationMetadata else { return nil }
            let metadata = LPLinkMetadata()
            metadata.title = "Link Cable"
            return metadata
        }
        return configuration
    }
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
    private var shared: GroupSession<LinkCableActivity>?

    /// Runs until its task is cancelled.
    func listen() async {
        for await session in LinkCableActivity.sessions() {
            let invitation = session.activity.invitation
            if invitation.device == ownDevice {
                // The other iPhone gets the invitation as long as the activity goes on.
                shared = session
                session.join()
            } else {
                receive(invitation)
                session.leave()
            }
        }
    }

    func receive(_ invitation: LinkInvitation) {
        receivedAt = .now
        pending = invitation
    }

    func takePending() -> LinkInvitation? {
        defer { pending = nil }
        return ContinuousClock.now - receivedAt < Self.lifetime ? pending : nil
    }

    /// Ends the shared activity once this iPhone's sheet has closed.
    func sheetClosed() {
        ownDevice = nil
        shared?.end()
        shared = nil
    }
}
