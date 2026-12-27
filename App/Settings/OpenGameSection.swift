import EmulatorDomain
import SwiftUI

/// What the settings over an open game change for every game.
struct OpenGameSettings {
    let soundMode: SoundMode
    let saveSoundMode: (SoundMode) throws -> Void
    /// False with Playtiles, whose buttons can't move.
    let canEditLayout: Bool
    /// Closes the settings and opens the layout editor over the game.
    let editLayout: () -> Void
}

/// The first section of the settings over an open game. It comes before the Game's own settings, so
/// both choices show without scrolling at half height.
struct OpenGameSection: View {
    let openGame: OpenGameSettings
    let isLocked: Bool
    /// Called after a saved change, so the open game applies it.
    let onChange: () -> Void
    let openPlus: () -> Void

    @State private var soundMode: SoundMode
    @State private var errorMessage: String?

    init(openGame: OpenGameSettings, isLocked: Bool, onChange: @escaping () -> Void, openPlus: @escaping () -> Void) {
        self.openGame = openGame
        self.isLocked = isLocked
        self.onChange = onChange
        self.openPlus = openPlus
        _soundMode = State(initialValue: openGame.soundMode)
    }

    var body: some View {
        Section {
            Picker("Sound", selection: Binding(get: { soundMode }, set: { choose($0) })) {
                ForEach(SoundMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            Button(action: isLocked ? openPlus : openGame.editLayout) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Edit Layout")
                            .foregroundStyle(openGame.canEditLayout ? Color.primary : Color.secondary)
                        if isLocked { PlusBadge() }
                    }
                    if !openGame.canEditLayout {
                        Text("Playtiles buttons stay under the tiles")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!openGame.canEditLayout)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        } header: {
            Text("All Games")
        }
    }

    private func choose(_ mode: SoundMode) {
        do {
            try openGame.saveSoundMode(mode)
            soundMode = mode
            errorMessage = nil
            onChange()
        } catch {
            errorMessage = "Could not save the setting: \(error.localizedDescription)"
        }
    }
}
