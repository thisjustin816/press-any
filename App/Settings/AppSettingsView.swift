import AssetStorage
import EmulatorApplication
import EmulatorDomain
import Foundation
import SwiftUI

/// App-wide settings, grouped into pages. Values are stored at the app scope, so a System, Game or
/// Build override still wins for that launch.
struct AppSettingsView: View {
    private let store: any SettingsStore
    @ObservedObject private var plus: PlusStore
    private let integrityChecker: ManagedAssetIntegrityChecker?
    private let libraryDeletion: LibraryDeletionOperations?
    private let games: (any GameRepository)?
    private let gameplayHardware: GameplayHardware?

    @State private var hasUnreadNews = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.libraryStorageContext) private var libraryStorageContext

    init(
        store: any SettingsStore,
        plus: PlusStore,
        integrityChecker: ManagedAssetIntegrityChecker? = nil,
        libraryDeletion: LibraryDeletionOperations? = nil,
        games: (any GameRepository)? = nil,
        gameplayHardware: GameplayHardware? = nil
    ) {
        self.store = store
        _plus = ObservedObject(wrappedValue: plus)
        self.integrityChecker = integrityChecker
        self.libraryDeletion = libraryDeletion
        self.games = games
        self.gameplayHardware = gameplayHardware
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    GameplayPresetRow(allGamesOn: systems, gameplayHardware: gameplayHardware, store: store, plus: plus)
                    ForEach(systems, id: \.self) { system in
                        NavigationLink(system.displayName) {
                            ScopedSettingsView(
                                title: "\(system.displayName) Settings",
                                scope: .system(system),
                                system: system,
                                gameID: nil,
                                buildID: nil,
                                store: store,
                                plus: plus,
                                inSheet: false,
                                gameplayHardware: gameplayHardware
                            )
                        }
                    }
                } header: {
                    Text("Gameplay")
                } footer: {
                    Text("Preset is how every game looks and sounds. A system’s page has its own Preset, Model and Screen Colors for that system’s games, and a Game or Build can still set its own.")
                }

                // The same order as a system's, Game's or Build's settings.
                Section {
                    NavigationLink {
                        DisplaySettingsPage(storage: storage, plus: plus)
                    } label: {
                        Label("Display", systemImage: "display")
                    }
                    NavigationLink {
                        ControlsSettingsPage(storage: storage, plus: plus)
                    } label: {
                        Label("Controls", systemImage: "gamecontroller")
                    }
                    NavigationLink {
                        PlayingSettingsPage(storage: storage, plus: plus)
                    } label: {
                        Label("Playing", systemImage: "play.circle")
                    }
                    NavigationLink {
                        AppIconSettingsPage(plus: plus)
                    } label: {
                        PlusTitle(showsBadge: !plus.isUnlocked) { Label("App Icon", systemImage: "paintpalette") }
                    }
                }

                if (libraryDeletion != nil && games != nil) || integrityChecker != nil || libraryStorageContext != nil {
                    Section {
                        NavigationLink("Library") {
                            LibrarySettingsView(store: store, integrityChecker: integrityChecker,
                                libraryDeletion: libraryDeletion, games: games, onCloseSettings: { dismiss() })
                        }
                    }
                }

                Section {
                    NavigationLink {
                        PlusView(store: plus)
                    } label: {
                        Label(PlusProduct.name, systemImage: "plus.circle")
                    }
                }

                Section {
                    NavigationLink { WhatsNewView() } label: {
                        HStack(spacing: 8) {
                            Text("What’s New")
                            if hasUnreadNews {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 8, height: 8)
                                    .accessibilityLabel("Not read yet")
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onAppear { hasUnreadNews = WhatsNew.isUnread() }
                    NavigationLink("How \(AppBrand.displayName) Works") { HowItWorksView() }
                    if let privacyURL = URL(string: "https://github.com/thisjustin816/press-any/blob/main/PRIVACY.md") {
                        Link("Privacy Policy", destination: privacyURL)
                    }
                    NavigationLink("Acknowledgements") { AcknowledgementsView() }
                } header: {
                    Text("About")
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var systems: [GameSystem] {
        [.gameBoy, .gameBoyColor] + (GameBoyAdvancePlay.isOn ? [.gameBoyAdvance] : [])
    }

    private var storage: AppSettingsStorage { AppSettingsStorage(store: store) }
}
