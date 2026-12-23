import EmulatorDomain
import SwiftUI

/// A brief message for a change the screen doesn't show by itself, such as a Game joining a
/// collection. Each has its own identity, so the same message shows again for the next change.
struct LibraryNotice: Equatable {
    let id = UUID()
    let text: String

    /// `count` is how many Games joined, which leaves out those already in the collection.
    static func added(_ count: Int, to collection: String) -> LibraryNotice {
        switch count {
        case 0: LibraryNotice(text: "Already in \(collection)")
        case 1: LibraryNotice(text: "Added to \(collection)")
        default: LibraryNotice(text: "Added \(count) Games to \(collection)")
        }
    }

    static func holdsEveryGame(_ collection: String) -> LibraryNotice {
        LibraryNotice(text: "\(collection) already has every Game")
    }

    static func removed(_ count: Int, from collection: String) -> LibraryNotice {
        LibraryNotice(text: count == 1 ? "Removed from \(collection)" : "Removed \(count) Games from \(collection)")
    }
}

extension View {
    /// Shows the notice over the bottom of the screen for a few seconds, with a tap, and speaks it
    /// to VoiceOver.
    func libraryNotice(_ notice: Binding<LibraryNotice?>) -> some View {
        modifier(LibraryNoticeModifier(notice: notice))
    }
}

private struct LibraryNoticeModifier: ViewModifier {
    @Binding var notice: LibraryNotice?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    Text(notice.text)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .padding(.horizontal)
                        // Clear of the scroll cue, which sits at the same edge.
                        .padding(.bottom, 48)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("library.notice")
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: notice)
            .uiHaptic(.success, trigger: notice) { _, new in new != nil }
            .task(id: notice) {
                guard let shown = notice else { return }
                // VoiceOver reads the screen again as the menu closes, which would cut this off.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                var announcement = AttributedString(shown.text)
                announcement.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(announcement).post()
                try? await Task.sleep(for: .seconds(3.5))
                if !Task.isCancelled { notice = nil }
            }
    }
}
