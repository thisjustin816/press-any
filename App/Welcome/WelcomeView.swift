import Foundation
import SwiftUI

/// What the app is and how the library and Quick Play work, shown at first launch until a fuller
/// walkthrough exists, and from Settings at any time.
struct WelcomeView: View {
    /// Shows what changed for someone who saw an earlier version of this screen. Only the launch
    /// after an update sets it; Settings never does.
    var showsUpdateNote = false
    /// Shown as Get Started at the bottom. Nil when Settings pushes this, where Back closes it.
    var onDone: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    WordmarkView(size: 34)
                        .accessibilityLabel(AppBrand.displayName)
                    Text("Every version, every save, one library.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                if showsUpdateNote {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Games Look Different")
                            .font(.headline)
                        Text(Self.updateNote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("welcome.updateNote")
                }

                ForEach(Self.topics) { topic in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(topic.title)
                                .font(.headline)
                            Text(topic.text)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: topic.symbol)
                            .font(.title2)
                            .foregroundStyle(Color(uiColor: AppBrand.Wordmark.accent))
                            .frame(width: 36)
                    }
                    .accessibilityElement(children: .combine)
                }

                if onDone != nil {
                    Text("Find this again in Settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .scrollOverflowCue()
        .safeAreaInset(edge: .bottom) {
            if let onDone {
                Button {
                    onDone()
                } label: {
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
        .navigationTitle(onDone == nil ? "How \(AppBrand.displayName) Works" : "")
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct Topic: Identifiable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    /// For players who had the app before gameplay presets: an untouched screen setting now
    /// resolves to Nostalgic instead of plain pixels.
    static let updateNote = "If you never changed how the screen looks, your games now use the Nostalgic preset and its screen filter. For sharp, unfiltered pixels, choose Clean under Preset in Settings. Settings you chose yourself stay as they were."

    private static let topics = [
        Topic(
            symbol: "square.grid.2x2",
            title: "Your Library",
            text: "Tap + and Import Files, or share a ROM, patch, save or zip to \(AppBrand.displayName) from Files or another app. The library keeps its own copy, so the original can be moved or deleted. Group games into collections you name, or give them tags. If \(AppBrand.displayName) isn’t in the share sheet, which can happen when another emulator is installed, use Import Files instead."
        ),
        Topic(
            symbol: "square.stack.3d.up",
            title: "Games and Builds",
            text: "Each game holds its Builds: versions, revisions and patched copies. Apply an IPS, BPS or UPS patch from a game’s page, or open it with Import File or the share sheet. The original Build stays as it was."
        ),
        Topic(
            symbol: "externaldrive",
            title: "Saves",
            text: "Each game keeps its saves in Save Profiles, written as you play. A .sav or .srm file you import becomes a new Save Profile. By default, a game opens again where you left off."
        ),
        Topic(
            symbol: "play.circle",
            title: "Quick Play",
            text: "Tap + and Quick Play ROM to play a file without adding it to the library. The session is kept for later under Quick Play Sessions, and Add to Library in the game menu adds it to the library."
        ),
        Topic(
            symbol: "gamecontroller",
            title: "In a Game",
            text: "Tap \(AppBrand.displayName) on the controller to pause and open the menu: Fast Forward, Quick Save and Quick Load, States, Start Recording, Settings, and Close Game. With \(PlusProduct.name), hold Rewind beside Resume to go back. A Bluetooth controller’s Menu button opens the same menu; press it again to close and resume. The touch controls hide while one is in use."
        ),
        Topic(
            symbol: "cable.connector",
            title: "Playing Together",
            text: "Choose Link Cable in the game menu to connect two iPhones, as a cable joins two Game Boys. Each of you plays your own game, with your own save."
        ),
        Topic(
            symbol: "tv",
            title: "How the Screen Looks",
            text: "Preset in Settings sets how games look and feel, for every game, a system, a game or a Build. Nostalgic, the default, is as you remember it, polished for today’s screens. Accurate is as the original looked and felt, on its own screen or on the television a Super Game Boy or Game Boy Player played on. Clean is just the game, with no effects added. All three are free."
        ),
        Topic(
            symbol: "folder",
            title: "Exports",
            text: "Export ROM and Export Save on a game’s page open the share sheet, where Save to Files keeps a copy in any folder. Export ROM can add a save, and a GB Studio game’s variable map, in one ZIP. Library backups go to the \(AppBrand.displayName) folder in Files. That folder belongs to the app, so deleting \(AppBrand.displayName) deletes it; share a backup to iCloud Drive or another place to keep it. Export Save can write the save at another size, for a cartridge whose save RAM differs from what the game declares."
        ),
        Topic(
            symbol: "hand.raised",
            title: "Bring Your Own Games",
            text: "\(AppBrand.displayName) comes with no games. Play homebrew, your own projects, or copies of cartridges you own."
        ),
    ]
}

/// When launch shows the welcome screen: once for each version of its content, and never in an
/// automated run, where it would cover the screen a test or screenshot expects.
enum WelcomeScreen {
    /// Raise this when the content changes enough that everyone should see it again.
    static let contentVersion = 3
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
        return defaults.integer(forKey: shownVersionKey) < contentVersion
    }

    /// Whether this person saw an earlier version of the screen, so this showing follows an update.
    /// Read it before `markShown`.
    static func followsUpdate(defaults: UserDefaults = .standard) -> Bool {
        let shown = defaults.integer(forKey: shownVersionKey)
        return shown > 0 && shown < contentVersion
    }

    static func markShown(defaults: UserDefaults = .standard) {
        defaults.set(contentVersion, forKey: shownVersionKey)
    }
}
