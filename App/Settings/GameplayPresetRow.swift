import EmulatorApplication
import EmulatorDomain
import Foundation
import SwiftUI

/// The Gameplay preset for one scope, or for every game when it has no system. Every built-in preset
/// is free; Custom is shown when the settings under Customize match none of them.
struct GameplayPresetRow: View {
    let scope: SettingsScope
    let system: GameSystem?
    let gameID: UUID?
    let buildID: UUID?
    /// The models games here play on; more than one where each game gets its own, as under
    /// Automatic.
    let hardware: [PresetHardware]
    let store: any SettingsStore
    @ObservedObject var plus: PlusStore
    let refreshToken: Int
    /// On a Game's or Build's short page: the row says only what it changed from.
    var isShort = false
    let onChange: () -> Void

    /// The systems whose own settings win over the preset for every game.
    var systems: [GameSystem] = []

    @State private var preset: GameplayPreset = .standard
    /// The preset this scope would play without its own choice, on the short page once it has one.
    @State private var changedFrom: GameplayPreset?
    @State private var systemsWithTheirOwn: [GameSystem] = []
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            // A second Text is the option's subtitle.
            ForEach(GameplayPreset.builtIn, id: \.self) { choice in
                Button { choose(choice) } label: {
                    Text(choice.displayName)
                    Text(Self.detail(choice, plusUnlocked: plus.isUnlocked))
                }
            }
            // Custom isn't a choice, so its option says when it shows.
            Button {} label: {
                Text(plus.gate.label(GameplayPreset.custom.displayName, needsPlus: true))
                Text(Self.detail(.custom, plusUnlocked: true))
            }
            .disabled(true)
            if let sameAsParent {
                Divider()
                Button(sameAsParent) { reset() }
            }
        } label: {
            SettingRowLayout {
                VStack(alignment: .leading, spacing: 2) {
                    PlusTitle(showsBadge: preset == .custom && !plus.isUnlocked) {
                        Text("Preset").foregroundStyle(Color.primary)
                    }
                    if let text = errorMessage ?? note {
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(errorMessage == nil ? Color.secondary : Color.red)
                    }
                }
                // A menu's label is centered otherwise.
                .multilineTextAlignment(.leading)
            } value: {
                HStack(spacing: 4) {
                    Text(plus.gate.label(preset.displayName, needsPlus: preset == .custom))
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .foregroundStyle(Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Gameplay Preset")
        .accessibilityValue([preset.displayName, errorMessage ?? note].compactMap { $0 }.joined(separator: ", "))
        .onAppear(perform: load)
        .onChange(of: refreshToken) { load() }
        .onChange(of: hardware) { load() }
    }

    /// Clears this scope's choice, named for where the preset comes from then.
    private var sameAsParent: String? {
        switch scope {
        case .app: nil
        case .system: "Same as All Games"
        case .game: "Same as \((system ?? .gameBoy).displayName)"
        case .build: "Same as Its Game"
        }
    }

    private var note: String? {
        if isShort { return changedFrom.map { "Default is \($0.displayName)" } }
        let detail = Self.detail(preset, plusUnlocked: plus.isUnlocked)
        guard !systemsWithTheirOwn.isEmpty else { return detail }
        let names = systemsWithTheirOwn.map(\.displayName).formatted(.list(type: .and))
        let sentence = detail.hasSuffix(".") ? detail : detail + "."
        return "\(sentence) \(names) \(systemsWithTheirOwn.count == 1 ? "has its" : "have their") own."
    }

    /// Each preset's description, under the Preset row and under its option in the menu. A preset
    /// sets more than the screen, and the same words fit every model.
    static func detail(_ preset: GameplayPreset, plusUnlocked: Bool) -> String {
        switch preset {
        case .standard: "As you remember it, polished for today's screens"
        case .accurate: "As the original looked and felt"
        case .clean: "Just the game, with no effects added"
        case .custom:
            plusUnlocked
                ? "Customize matches no preset"
                : "Kept from earlier settings. Changing them needs \(PlusProduct.name)."
        }
    }

    private func choose(_ newPreset: GameplayPreset) {
        do {
            let settings = GameplayPresetSettings(store: store)
            if let system {
                try settings.apply(newPreset, at: scope, hardware: hardware, system: system, gameID: gameID, buildID: buildID)
            } else {
                try settings.applyToAllGames(newPreset)
            }
            errorMessage = nil
            onChange()
            load()
        } catch {
            errorMessage = "Could not save the preset: \(error.localizedDescription)"
        }
    }

    private func reset() {
        do {
            try GameplayPresetSettings(store: store).reset(at: scope)
            errorMessage = nil
            onChange()
            load()
        } catch {
            errorMessage = "Could not reset the preset: \(error.localizedDescription)"
        }
    }

    private func inheritedPreset(_ settings: GameplayPresetSettings, system: GameSystem) -> GameplayPreset {
        switch scope {
        case .app, .system: settings.presetForAllGames(hardware: hardware)
        case .game: settings.resolvedPreset(system: system, hardware: hardware)
        case .build: settings.resolvedPreset(system: system, gameID: gameID, hardware: hardware)
        }
    }

    private func load() {
        let settings = GameplayPresetSettings(store: store)
        if let system {
            preset = settings.resolvedPreset(system: system, gameID: gameID, buildID: buildID, hardware: hardware)
            guard isShort else { return }
            changedFrom = settings.setsItsOwn(at: scope) ? inheritedPreset(settings, system: system) : nil
        } else {
            preset = settings.presetForAllGames(hardware: hardware)
            systemsWithTheirOwn = systems.filter { settings.setsItsOwn(at: .system($0)) }
        }
    }
}

extension GameplayPresetRow {
    /// The preset for every game on `systems`, at the top of Settings.
    init(allGamesOn systems: [GameSystem], gameplayHardware: GameplayHardware?, store: any SettingsStore, plus: PlusStore) {
        self.init(
            scope: .app, system: nil, gameID: nil, buildID: nil,
            hardware: systems.flatMap { system in
                gameplayHardware?.presetHardware(system: system)
                    ?? HardwareModel.automaticChoices(for: system).map { PresetHardware(automatic: $0) }
            },
            store: store, plus: plus, refreshToken: 0, onChange: {}, systems: systems
        )
    }
}
