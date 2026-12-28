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
    @State private var lastBackup: Date?
    /// The systems with a setting of their own.
    @State private var changedSystems: [GameSystem] = []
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
                } footer: {
                    Text("How every game looks and sounds.")
                }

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
                        SoundAndSpeedSettingsPage(storage: storage, plus: plus)
                    } label: {
                        Label("Sound and Speed", systemImage: "speaker.wave.2")
                    }
                    NavigationLink {
                        SavesAndStatesSettingsPage(storage: storage, plus: plus)
                    } label: {
                        Label("Saves and States", systemImage: "tray.and.arrow.down")
                    }
                }

                Section("Only for One System") {
                    ForEach(systems, id: \.self) { system in
                        NavigationLink {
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
                        } label: {
                            valueRow(changedSystems.contains(system) ? "Changed" : nil) { Text(system.displayName) }
                        }
                    }
                }

                if (libraryDeletion != nil && games != nil) || integrityChecker != nil || libraryStorageContext != nil {
                    Section {
                        NavigationLink {
                            LibrarySettingsView(store: store, integrityChecker: integrityChecker,
                                libraryDeletion: libraryDeletion, games: games, onCloseSettings: { dismiss() })
                        } label: {
                            valueRow(lastBackup.map { "Backed up \($0.formatted(.dateTime.month(.abbreviated).day()))" }) {
                                Label("Library", systemImage: "books.vertical")
                            }
                        }
                    }
                }

                Section {
                    NavigationLink {
                        PlusView(store: plus)
                    } label: {
                        Label(PlusProduct.name, systemImage: "plus.circle")
                    }
                    NavigationLink {
                        AppIconSettingsPage(plus: plus)
                    } label: {
                        PlusTitle(showsBadge: !plus.isUnlocked) { Label("App Icon", systemImage: "paintpalette") }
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
            // Again after each page, which may have changed what the rows say.
            .onAppear {
                hasUnreadNews = WhatsNew.isUnread()
                lastBackup = LibraryBackupViewModel.lastBackup()
                let resolver = SettingsResolver(store: store)
                changedSystems = systems.filter { !resolver.keysSet(at: .system($0), system: $0).isEmpty }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func valueRow(_ value: String?, @ViewBuilder title: () -> some View) -> some View {
        SettingRowLayout(title: title) {
            if let value { Text(value).foregroundStyle(Color.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    private var systems: [GameSystem] {
        [.gameBoy, .gameBoyColor] + (GameBoyAdvancePlay.isOn ? [.gameBoyAdvance] : [])
    }

    private var storage: AppSettingsStorage { AppSettingsStorage(store: store) }
}
