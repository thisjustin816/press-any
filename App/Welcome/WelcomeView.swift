import Foundation
import SwiftUI

/// The one screen a first launch shows: how to add a game, what the library keeps and how to reach
/// the game menu. How it all works is in Settings, for whoever wants more.
struct WelcomeView: View {
    let onDone: () -> Void

    var body: some View {
        // Scrolls only where it doesn't fit, as at the largest text, so nothing hints at more below it.
        ViewThatFits(in: .vertical) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ScrollView { content }.scrollOverflowCue()
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onDone) {
                Text("Get Started")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(uiColor: AppBrand.Colors.button))
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.bar)
            .accessibilityIdentifier("welcome.getStarted")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                WordmarkView(size: 34)
                    .accessibilityLabel(AppBrand.displayName)
                Text("Every version, every save, one library.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            HelpTopicList(topics: Self.topics)
            Text("Settings has more, under How \(AppBrand.displayName) Works.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .padding(.top, 24)
    }

    private static let topics = [
        HelpTopic(
            symbol: "plus.circle",
            title: "Bring your own games",
            text: "\(AppBrand.displayName) comes with none. Tap + and Import Files to add yours."
        ),
        HelpTopic(
            symbol: "square.stack.3d.up",
            title: "Everything stays together",
            text: "Each game keeps its versions, patches, and saves in one place."
        ),
        HelpTopic(
            symbol: "gamecontroller",
            title: "Tap the logo while you play",
            text: "It pauses the game and opens the menu."
        ),
    ]
}

/// How the library, Quick Play and the rest work, from Settings.
struct HowItWorksView: View {
    var body: some View {
        ScrollView {
            HelpTopicList(topics: Self.topics)
                .padding(24)
        }
        .scrollOverflowCue()
        .navigationTitle("How \(AppBrand.displayName) Works")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let topics = [
        HelpTopic(
            symbol: "square.grid.2x2",
            title: "Your Library",
            text: "Tap + and Import Files, or share a ROM, patch, save or zip to \(AppBrand.displayName) from Files or another app. The library keeps its own copy, so the original can be moved or deleted. Group games into collections you name, or give them tags. If \(AppBrand.displayName) isn’t in the share sheet, which can happen when another emulator is installed, use Import Files instead."
        ),
        HelpTopic(
            symbol: "square.stack.3d.up",
            title: "Games and Builds",
            text: "Each game holds its Builds: versions, revisions and patched copies. Apply an IPS, BPS or UPS patch from a game’s page, or open it with Import File or the share sheet. The original Build stays as it was."
        ),
        HelpTopic(
            symbol: "externaldrive",
            title: "Saves",
            text: "Each game keeps its saves in Save Profiles, written as you play. A .sav or .srm file you import becomes a new Save Profile. By default, a game opens again where you left off."
        ),
        HelpTopic(
            symbol: "play.circle",
            title: "Quick Play",
            text: "Tap + and Quick Play ROM to play a file without adding it to the library. The session is kept for later under Quick Play Sessions, and Add to Library in the game menu adds it to the library."
        ),
        HelpTopic(
            symbol: "gamecontroller",
            title: "In a Game",
            text: "Tap \(AppBrand.displayName) on the controller to pause and open the menu: Fast Forward, Quick Save and Quick Load, States, Start Recording, Settings, and Close Game. With \(PlusProduct.name), hold Rewind beside Resume to go back. A Bluetooth controller’s Menu button opens the same menu; press it again to close and resume. The touch controls hide while one is in use."
        ),
        HelpTopic(
            symbol: "cable.connector",
            title: "Playing Together",
            text: "Link two nearby iPhones from the game menu, as a cable joins two Game Boys. Each of you plays your own game, with your own save."
        ),
        HelpTopic(
            symbol: "tv",
            title: "How the Screen Looks",
            text: "Preset in Settings sets how games look and feel, for every game, a system, a game or a Build. Nostalgic, the default, is as you remember it, polished for today’s screens. Accurate is as the original looked and felt, on its own screen or on the television a Super Game Boy or Game Boy Player played on. Clean is just the game, with no effects added. All three are free."
        ),
        HelpTopic(
            symbol: "folder",
            title: "Exports",
            text: "Export ROM and Export Save on a game’s page open the share sheet, where Save to Files keeps a copy in any folder. Export ROM can add a save, and a GB Studio game’s variable map, in one ZIP. Library backups go to the \(AppBrand.displayName) folder in Files. That folder belongs to the app, so deleting \(AppBrand.displayName) deletes it; share a backup to iCloud Drive or another place to keep it. Export Save can write the save at another size, for a cartridge whose save RAM differs from what the game declares."
        ),
        HelpTopic(
            symbol: "hand.raised",
            title: "Bring Your Own Games",
            text: "\(AppBrand.displayName) comes with no games. Play homebrew, your own projects, or copies of cartridges you own."
        ),
    ]
}

private struct HelpTopic: Identifiable {
    let symbol: String
    let title: String
    let text: String
    var id: String { title }
}

private struct HelpTopicList: View {
    let topics: [HelpTopic]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest text sizes the symbol goes above its topic, which leaves the text the full width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        VStack(alignment: .leading, spacing: 28) {
            ForEach(topics) { topic in
                layout {
                    Image(systemName: topic.symbol)
                        .font(.title2)
                        .foregroundStyle(Color(uiColor: AppBrand.Wordmark.accent))
                        .frame(minWidth: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(topic.title)
                            .font(.headline)
                        Text(topic.text)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// When launch shows the welcome screen: once, and never in an automated run, where it would cover
/// the screen a test or screenshot expects.
enum WelcomeScreen {
    static let shownVersionKey = "welcome.shownVersion"

    /// An automated run also marks it shown, so a later launch the system starts on its own, such
    /// as one from the share sheet, doesn't show it either.
    static func showsAtLaunch(
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        let automated = environment["XCTestConfigurationFilePath"] != nil
            || defaults.string(forKey: "UITestLibrary") != nil
            || ScreenshotScene.current != nil
        if automated {
            markShown(defaults: defaults)
            return false
        }
        return defaults.integer(forKey: shownVersionKey) == 0
    }

    /// Someone new has nothing to catch up on, so What's New counts as read.
    static func markShown(defaults: UserDefaults = .standard) {
        // Earlier versions of the app stored the version of this screen's text here, up to 3.
        defaults.set(max(3, defaults.integer(forKey: shownVersionKey)), forKey: shownVersionKey)
        WhatsNew.markRead(defaults: defaults)
    }
}
