import EmulatorDomain
import SwiftUI

/// A brief message for a change the screen doesn't show by itself, such as Games leaving a
/// collection. Each has its own identity, so the same message shows again for the next change.
struct LibraryNotice: Equatable {
    /// Games taken out of a collection, which Undo puts back.
    struct Removal: Equatable {
        let gameIDs: Set<UUID>
        let collectionID: UUID
    }

    let id = UUID()
    let text: String
    var removal: Removal?

    static func added(_ count: Int, to collection: String) -> LibraryNotice {
        LibraryNotice(text: count == 1 ? "Added to \(collection)" : "Added \(count) Games to \(collection)")
    }

    static func holdsEveryGame(_ collection: String) -> LibraryNotice {
        LibraryNotice(text: "\(collection) already has every Game")
    }

    static func removed(_ gameIDs: Set<UUID>, from collection: GameCollection) -> LibraryNotice {
        LibraryNotice(
            text: gameIDs.count == 1 ? "Removed from \(collection.name)" : "Removed \(gameIDs.count) Games from \(collection.name)",
            removal: Removal(gameIDs: gameIDs, collectionID: collection.id)
        )
    }
}

extension View {
    /// Shows the notice over the bottom of the screen for a few seconds, with a tap, and speaks it
    /// to VoiceOver. A removal offers Undo and stays longer.
    func libraryNotice(_ notice: Binding<LibraryNotice?>, undo: @escaping (LibraryNotice.Removal) -> Void) -> some View {
        modifier(LibraryNoticeModifier(notice: notice, undo: undo))
    }
}

private struct LibraryNoticeModifier: ViewModifier {
    @Binding var notice: LibraryNotice?
    let undo: (LibraryNotice.Removal) -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    message(notice)
                        // Clear of the scroll cue, which sits at the same edge.
                        .padding(.horizontal)
                        .padding(.bottom, 48)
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
                var announcement = AttributedString(shown.removal == nil ? shown.text : "\(shown.text). Undo is available.")
                announcement.accessibilitySpeechAnnouncementPriority = .high
                AccessibilityNotification.Announcement(announcement).post()
                // Reaching the button takes longer with VoiceOver.
                let seconds: Double = shown.removal == nil ? 3.5 : hasVoiceOver ? 30 : 7
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { notice = nil }
            }
    }

    /// In reversed colors, so it stands apart from the Games in light and dark.
    private func message(_ notice: LibraryNotice) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 16))
        return layout { parts(notice) }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color(uiColor: .systemBackground))
        .padding(.horizontal, 16)
        .background(Color(uiColor: .label), in: RoundedRectangle(cornerRadius: 22))
        .allowsHitTesting(notice.removal != nil)
    }

    @ViewBuilder
    private func parts(_ notice: LibraryNotice) -> some View {
        Text(notice.text)
            .multilineTextAlignment(.center)
            .padding(.vertical, 12)
            .accessibilityIdentifier("library.notice")
        if let removal = notice.removal {
            Button {
                self.notice = nil
                undo(removal)
            } label: {
                Text("Undo").underline().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("library.undoRemoval")
        }
    }
}
