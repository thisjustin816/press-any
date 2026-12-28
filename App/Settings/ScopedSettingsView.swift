import EmulatorApplication
import EmulatorDomain
import Foundation
import GameplayInput
import SwiftUI

/// Settings overridden for one system, Game or Build. Each setting either inherits, showing the
/// value it gets and where that value comes from, or holds its own value until it is reset to
/// inherit. A Game, a Build or an open game opens on a short page, what it changes and the settings
/// players change most, with the whole form under All Settings.
struct ScopedSettingsView: View {
    static let audioFilterExplanation = "Accurate passes the sound through the filter on a Game Boy's own output, which removes the steady level some games leave on a silent sound channel. Off plays the sound as the chip makes it, and in those games it can click."
    static let buttonBounceExplanation = "Button Bounce makes a button chatter briefly after each press and release, as the hardware's contacts do. Turn it off if a game counts one tap twice."
    static let bordersExplanation = "Super Game Boy Borders shows the border some Game Boy games draw around the picture on a Super Game Boy. The picture gets smaller. If you chose a Model yourself, it has to be a Super Game Boy or Game Boy Player. Some open games restart when you change this."
    let title: String
    let scope: SettingsScope
    let system: GameSystem
    let gameID: UUID?
    let buildID: UUID?
    let store: any SettingsStore
    /// Plus options stay listed without it, and choosing one opens the Plus screen.
    @ObservedObject var plus: PlusStore
    /// Called after each saved change, so an open game can apply it.
    var onChange: (() -> Void)?
    /// False when App Settings pushes it as a page, which has its own navigation and Done.
    var inSheet = true
    /// A game whose header marks it for a Game Boy Color only, which the Model picker notes under
    /// Game Boy. Some such games still play on a Game Boy, so the note doesn't say they can't.
    var marksGameBoyColorOnly = false
    /// A Game Boy Camera cartridge, which shows the Game Boy Camera setting. System pages always
    /// show it, since they set it for every camera game.
    var hasCamera = false
    /// What games here play on. Without it, as in previews, the Model setting decides, and
    /// Automatic counts as every model it picks among for the system.
    var gameplayHardware: GameplayHardware?
    /// Set when the sheet opens over a game, which adds what applies to every game.
    var openGame: OpenGameSettings?

    /// The Game Boy Advance core has one model and runs no Game Boy hardware options, so settings for
    /// those stay out.
    private var isGameBoyAdvance: Bool { system == .gameBoyAdvance }

    @Environment(\.dismiss) private var dismiss
    @State private var lockedFeature: PlusRoadmap.Item?
    /// The models games here run on, as the presets read them, which decide the preset values, the
    /// Screen Colors row and which Customize rows show. Read again after each change.
    @State private var hardware: [PresetHardware]?
    @State private var settingsRevision = 0
    @State private var presetError: String?
    /// The rows under Changed, read when the short page appears, so choosing a value doesn't move its
    /// row from under the finger.
    @State private var changedKeys: [SettingKey]?

    var body: some View {
        Group {
            if inSheet {
                NavigationStack {
                    form.toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
                }
            } else {
                form
            }
        }
        .plusSheet(feature: $lockedFeature, store: plus)
    }

    @ViewBuilder private var form: some View {
        switch scope {
        case .game, .build: shortForm
        // Quick Play's own settings are its system's.
        case .system where openGame != nil: shortForm
        case .app, .system: fullForm(title: title)
        }
    }

    private var shortForm: some View {
        let changed = (changedKeys ?? currentChangedKeys()).filter(isListed)
        return Form {
            if !changed.isEmpty {
                Section("Changed for \(shortSubject)") {
                    ForEach(changed, id: \.self) { settingRow($0, isShort: true) }
                }
            }
            if let presetError { Section { Text(presetError).foregroundStyle(.red) } }
            let common = Self.commonKeys.filter { !changed.contains($0) && isListed($0) }
            if !common.isEmpty {
                Section {
                    ForEach(common, id: \.self) { settingRow($0, isShort: true) }
                } footer: {
                    Text(shortFooter(changesNothing: currentChangedKeys().isEmpty))
                }
            }
            Section {
                NavigationLink("All Settings") { fullForm(title: "All Settings") }
                    .accessibilityIdentifier("scopedSettings.all")
            } footer: {
                Text(isGameBoyAdvance ? "Orientation, rewind, and the rest." : "Model, borders, rewind, and the rest.")
            }
            if let openGame {
                OpenGameSection(openGame: openGame, isLocked: !plus.isUnlocked, onChange: { onChange?() }) {
                    lockedFeature = .layoutEditor
                }
            }
        }
        .scrollOverflowCue()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshModel()
            changedKeys = currentChangedKeys()
        }
        .onChange(of: plus.isUnlocked) { refreshModel() }
    }

    private static let commonKeys: [SettingKey] = [.gameplayPreset, .dmgPalette, .controllerLayout, .fastForwardSpeed]

    private var shortSubject: String {
        switch scope {
        case .build: "This Build"
        case .game: "This Game"
        case .app, .system: system.displayName
        }
    }

    func shortFooter(changesNothing: Bool) -> String {
        let (who, parent, reach) = switch scope {
        case .build: ("This Build follows", "its Game’s settings", "only this Build")
        case .game: ("This game follows", "your Settings", "only this game")
        case .app, .system: ("\(system.displayName) games follow", "your Settings", "every \(system.displayName) game")
        }
        return "\(changesNothing ? who : "What you haven’t changed follows") \(parent). Anything you choose here changes \(reach)."
    }

    private func currentChangedKeys() -> [SettingKey] {
        SettingsResolver(store: store).keysSet(at: scope, system: system)
    }

    /// Screen Colors show only where the hardware has a palette to choose, or to say the game sets them.
    private func isListed(_ key: SettingKey) -> Bool {
        switch key {
        case .dmgPalette:
            guard !isGameBoyAdvance else { return false }
            if case .correction = screenColorChoices { return false }
            return true
        case .gameBoyCamera: return hasCamera || gameID == nil
        default: return true
        }
    }

    private func fullForm(title: String) -> some View {
        Form {
            gameplayPresetSection
            if let presetError { Section { Text(presetError).foregroundStyle(.red) } }
            displaySection
            controlsSection
            fastForwardSection
            slowMotionSection
            rewindSection
            savesAndStatesSection
            if !isGameBoyAdvance, isListed(.gameBoyCamera) { Section("Game Boy Camera") { settingRow(.gameBoyCamera) } }
        }
        .scrollOverflowCue()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refreshModel)
        .onChange(of: plus.isUnlocked) { refreshModel() }
    }

    private func refreshModel() {
        hardware = currentHardware()
    }

    private func settingsChanged() {
        let previous = hardware ?? currentHardware()
        let current = currentHardware()
        do {
            try GameplayPresetSettings(store: store).retargetBuiltInPreset(
                from: previous, to: current, at: scope, system: system, gameID: gameID, buildID: buildID
            )
            presetError = nil
        } catch {
            presetError = "Could not apply the preset to this Model: \(error.localizedDescription)"
        }
        hardware = current
        settingsRevision += 1
        onChange?()
    }

    /// Never Automatic and never empty: a Build's own model, each of a Game's Builds' models, or
    /// for a system on Automatic every model Automatic picks among, since each game gets its own.
    /// Without Plus every game plays on Automatic.
    var resolvedHardware: [HardwareModel] {
        var models: [HardwareModel] = []
        for model in resolvedPresetHardware.map(\.model) where !models.contains(model) {
            models.append(model)
        }
        return models
    }

    /// The same models as the presets read them, where a Game Boy Advance Automatic picked for a
    /// game's Game Boy Advance features differs from one chosen by hand.
    var resolvedPresetHardware: [PresetHardware] {
        hardware ?? currentHardware()
    }

    private func currentHardware() -> [PresetHardware] {
        if let gameplayHardware {
            return gameplayHardware.presetHardware(system: system, gameID: gameID, buildID: buildID)
        }
        let stored = try? SettingsResolver(store: store).decode(
            HardwareModel.self,
            key: SettingKey.hardwareModel.rawValue,
            system: system,
            gameID: gameID,
            buildID: buildID
        )
        let model = plus.isUnlocked ? stored ?? .automatic : .automatic
        return model == .automatic
            ? HardwareModel.automaticChoices(for: system).map { PresetHardware(automatic: $0) }
            : [PresetHardware(model)]
    }

    /// The model whose values a Customize row shows by default: the first here that has the
    /// setting, or the first here when none does.
    private func defaultsHardware(for key: SettingKey) -> PresetHardware {
        let models = resolvedPresetHardware
        let match: PresetHardware? = switch key {
        case .colorCorrection: models.first { ScreenColorChoices.correctsColors($0.model) }
        case .advanceColors: models.first(where: \.model.isGameBoyAdvance)
        default: nil
        }
        return match ?? models[0]
    }

    private var gameplayPresetSection: some View {
        Section {
            settingRow(.gameplayPreset)
            if !isGameBoyAdvance {
                settingRow(.hardwareModel)
                settingRow(.dmgPalette)
            }
            NavigationLink {
                Form {
                    Section {
                        customGameplayRows
                    } footer: {
                        Text(Self.customizeFooter(plus.gate, system: system))
                    }
                }
                .scrollOverflowCue()
                .navigationTitle("Customize")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                PlusTitle(showsBadge: !plus.isUnlocked) { Text("Customize") }
            }
        } header: {
            Text("Gameplay")
        } footer: {
            Text(Self.gameplayFooter(for: system))
        }
    }

    static func gameplayFooter(for system: GameSystem) -> String {
        let presets = system == .gameBoyAdvance
            ? "each set the screen and frame blending. Every preset is free."
            : "each set the screen, frame blending, Button Bounce and the audio filter for the Model. Every preset and Screen Colors are free."
        return "\(GameplayPreset.standardName), Accurate and Clean \(presets) Customize changes the settings a preset sets, one by one, with \(PlusProduct.name)."
    }

    static func customizeFooter(_ gate: PlusGate, system: GameSystem) -> String {
        let rules = gate.isLocked(true)
            ? "Changing these needs \(PlusProduct.name). Choosing one opens the Plus screen and changes nothing."
            : "A change here makes the preset Custom, until every value matches a preset again."
        guard system != .gameBoyAdvance else { return rules }
        return rules + " Every display filter works on every Model. " + buttonBounceExplanation
    }

    /// What a Customize row shows when nothing sets it: the standard preset's value on the hardware.
    private func standard(_ key: SettingKey) -> GameplayPresetValues {
        GameplayPresetValues.standard(for: defaultsHardware(for: key))
    }

    /// Color Correction shows when any game here plays on a model that corrects colors.
    @ViewBuilder private var customGameplayRows: some View {
        if resolvedHardware.contains(where: ScreenColorChoices.correctsColors) {
            let corrections = ColorCorrection.allCases
            InheritableSettingRow(
                title: "Color Correction",
                key: .colorCorrection,
                defaultValue: standard(.colorCorrection).colorCorrection ?? ColorCorrection.defaultValue,
                options: corrections.map { ($0, $0.displayName) },
                optionSubtitle: { $0.summary },
                listSections: [SettingOptionSection(title: "Color Correction", values: corrections)],
                explanation: ColorCorrection.explanation,
                reloadToken: settingsRevision,
                context: context
            )
        }
        if !isGameBoyAdvance, resolvedHardware.contains(where: \.isGameBoyAdvance) {
            InheritableSettingRow(
                title: "Game Boy Advance Colors",
                key: .advanceColors,
                defaultValue: standard(.advanceColors).advanceColors ?? AdvanceColors.gameBoyAdvance,
                options: AdvanceColors.allCases.map { ($0, $0.displayName) },
                listSections: [SettingOptionSection(title: "Game Boy Advance Colors", values: AdvanceColors.allCases)],
                explanation: AdvanceColors.explanation,
                reloadToken: settingsRevision,
                context: context
            )
        }
        InheritableSettingRow(
            title: "Display Filter",
            key: .lcdFilter,
            defaultValue: standard(.lcdFilter).displayFilter,
            options: DisplayFilter.selectable.map { ($0, $0.displayName) },
            reloadToken: settingsRevision,
            context: context
        )
        InheritableSettingRow(
            title: "Frame Blending",
            key: .frameBlending,
            defaultValue: standard(.frameBlending).frameBlending,
            options: FrameBlending.allCases.map { ($0, $0.displayName) },
            reloadToken: settingsRevision,
            context: context
        )
        if !isGameBoyAdvance { gameBoyHardwareRows }
    }

    @ViewBuilder private var gameBoyHardwareRows: some View {
        InheritableSettingRow(
            title: "Button Bounce",
            key: .buttonBounce,
            defaultValue: standard(.buttonBounce).buttonBounce,
            options: [(true, "On"), (false, "Off")],
            reloadToken: settingsRevision,
            context: context
        )
        InheritableSettingRow(
            title: "Audio Filter",
            key: .audioFilter,
            defaultValue: standard(.audioFilter).audioFilter,
            options: AudioFilter.allCases.map { ($0, $0.displayName) },
            explanation: Self.audioFilterExplanation,
            reloadToken: settingsRevision,
            context: context
        )
    }

    /// One setting's row, in the whole form or on the short page, where its title stands without a
    /// section's and its note only says what it changed from.
    @ViewBuilder private func settingRow(_ key: SettingKey, isShort: Bool = false) -> some View {
        let context = rowContext(isShort: isShort)
        switch key {
        case .gameplayPreset:
            GameplayPresetRow(
                scope: scope,
                system: system,
                gameID: gameID,
                buildID: buildID,
                hardware: resolvedPresetHardware,
                store: store,
                plus: plus,
                refreshToken: settingsRevision,
                isShort: isShort,
                onChange: {
                    settingsRevision += 1
                    onChange?()
                }
            )
        case .dmgPalette:
            screenColors(context)
        case .orientation:
            InheritableSettingRow(
                title: "Orientation",
                key: .orientation,
                defaultValue: ScreenOrientation.automatic,
                options: [(.automatic, "Automatic"), (.portrait, "Portrait"), (.landscape, "Landscape")],
                reloadToken: settingsRevision,
                context: context
            )
        case .screenScaling:
            InheritableSettingRow(
                title: "Screen Scaling",
                key: .screenScaling,
                defaultValue: ScreenScaling.integer,
                options: [(.integer, "Integer"), (.fill, "Fill")],
                reloadToken: settingsRevision,
                context: context
            )
        case .superGameBoyBorders:
            InheritableSettingRow(
                title: "Super Game Boy Borders",
                key: .superGameBoyBorders,
                defaultValue: false,
                options: [(true, "On"), (false, "Off")],
                needsPlus: { $0 },
                reloadToken: settingsRevision,
                context: context
            )
        case .controllerLayout:
            InheritableSettingRow(
                title: "Controller Layout",
                key: .controllerLayout,
                defaultValue: TouchControlStyle.gameBoy,
                options: [(.gameBoy, isGameBoyAdvance ? "Game Boy Advance" : "Game Boy"), (.playtiles, "Playtiles")],
                isAvailable: ControllerLayoutAvailability.isAvailable,
                reloadToken: settingsRevision,
                context: context
            )
        case .fastForwardSpeed:
            InheritableSettingRow(
                title: isShort ? "Fast Forward Speed" : "Speed",
                key: .fastForwardSpeed,
                defaultValue: FastForwardSpeed.x2,
                options: FastForwardSpeed.allCases.map { ($0, $0.displayName) },
                reloadToken: settingsRevision,
                context: context
            )
        case .fastForwardAudio:
            InheritableSettingRow(
                title: isShort ? "Fast Forward Audio" : "Audio",
                key: .fastForwardAudio,
                defaultValue: FastForwardAudio.muted,
                options: FastForwardAudio.allCases.map { ($0, $0.displayName) },
                reloadToken: settingsRevision,
                context: context
            )
        case .slowMotionAudio:
            InheritableSettingRow(
                title: isShort ? "Slow Motion Audio" : "Audio",
                key: .slowMotionAudio,
                defaultValue: SlowMotionAudio.muted,
                options: SlowMotionAudio.allCases.map { ($0, $0.displayName) },
                needsPlus: \.needsPlus,
                reloadToken: settingsRevision,
                context: context
            )
        case .rewindLength:
            InheritableSettingRow(
                title: isShort ? "Rewind Length" : "Length",
                key: .rewindLength,
                defaultValue: RewindLength.defaultValue,
                options: RewindLength.allCases.map { ($0, $0.displayName) },
                needsPlus: \.needsPlus,
                valueWithoutPlus: .off,
                reloadToken: settingsRevision,
                context: context
            )
        case .timedStates:
            InheritableSettingRow(
                title: "Timed States",
                key: .timedStates,
                defaultValue: TimedStates.off,
                options: TimedStates.allCases.map { ($0, $0.displayName) },
                needsPlus: \.needsPlus,
                reloadToken: settingsRevision,
                context: context
            )
        case .autoResumePolicy:
            InheritableSettingRow(
                title: "Resume Games",
                key: .autoResumePolicy,
                defaultValue: AutoResumePolicy.always,
                options: [(.always, "Always"), (.ask, "Ask"), (.never, "Never")],
                reloadToken: settingsRevision,
                context: context
            )
        case .skipBootAnimation:
            InheritableSettingRow(
                title: "Skip Boot Logo",
                key: .skipBootAnimation,
                defaultValue: false,
                options: [(true, "On"), (false, "Off")],
                reloadToken: settingsRevision,
                context: context
            )
        case .gameBoyCamera:
            InheritableSettingRow(
                title: "Camera",
                key: .gameBoyCamera,
                defaultValue: GameBoyCamera.defaultValue,
                options: GameBoyCamera.allCases.map { ($0, $0.displayName) },
                listSections: [SettingOptionSection(title: "Camera", values: GameBoyCamera.allCases)],
                explanation: GameBoyCamera.explanation,
                reloadToken: settingsRevision,
                context: context
            )
        case .hardwareModel:
            InheritableSettingRow(
                title: "Model",
                key: .hardwareModel,
                defaultValue: HardwareModel.automatic,
                options: HardwareModel.allCases.map { ($0, $0.displayName) },
                optionSubtitle: { $0 == .automatic ? HardwareModel.automaticSummary : nil },
                listSections: modelSections,
                explanation: plus.isUnlocked ? HardwareModel.settingExplanation : HardwareModel.lockedExplanation,
                needsPlus: \.needsPlus,
                reloadToken: settingsRevision,
                context: context
            )
        default:
            EmptyView()
        }
    }

    private var displaySection: some View {
        Section {
            settingRow(.orientation)
            settingRow(.screenScaling)
            if !isGameBoyAdvance {
                settingRow(.superGameBoyBorders)
                settingRow(.skipBootAnimation)
            }
        } header: {
            Text("Display")
        } footer: {
            if !isGameBoyAdvance { Text(Self.bordersExplanation) }
        }
    }

    private var controlsSection: some View {
        Section {
            settingRow(.controllerLayout)
        } header: {
            Text("Controls")
        } footer: {
            if !ControllerLayoutAvailability.supportsPlaytiles {
                Text(ControllerLayoutAvailability.unavailableMessage)
            }
        }
    }

    /// Named as on App Settings' Sound and Speed page: Speed and Audio under Fast Forward.
    private var fastForwardSection: some View {
        Section("Fast Forward") {
            settingRow(.fastForwardSpeed)
            settingRow(.fastForwardAudio)
        }
    }

    private var slowMotionSection: some View {
        Section("Slow Motion") {
            settingRow(.slowMotionAudio)
        }
    }

    private var rewindSection: some View {
        Section("Rewind") {
            settingRow(.rewindLength)
        }
    }

    private var savesAndStatesSection: some View {
        Section("Saves and States") {
            settingRow(.autoResumePolicy)
            settingRow(.timedStates)
        }
    }

    /// Automatic on its own, then each console's models.
    var modelSections: [SettingOptionSection<HardwareModel>] {
        [SettingOptionSection(values: [.automatic])] + HardwareConsole.allCases.map { console in
            SettingOptionSection(
                title: console.displayName,
                values: console.models,
                footer: console == .gameBoy && marksGameBoyColorOnly
                    ? "This game is made for a Game Boy Color. On these models it may play in black and white, or only show a message that it needs one."
                    : nil
            )
        }
    }

    /// The palette an unset Screen Colors shows: the Pocket's own where every game here that shows
    /// a palette plays on a Pocket, the original Game Boy's otherwise.
    private var paletteDefault: DMGPalette {
        let palettes = resolvedHardware.map { $0 == .automatic ? .gameBoyPocket : $0 }
            .filter { $0 == .gameBoy || $0 == .gameBoyPocket }
        return !palettes.isEmpty && palettes.allSatisfy { $0 == .gameBoyPocket } ? .pocket : .dmgGreen
    }

    var screenColorChoices: ScreenColorChoices { ScreenColorChoices(hardware: resolvedHardware) }

    /// A palette for hardware that shows one, free and outside the presets. Game Boy Color colors
    /// are Color Correction, under Customize.
    @ViewBuilder private func screenColors(_ context: InheritableSettingContext) -> some View {
        switch screenColorChoices {
        case .dmg(let palettes):
            let custom = CustomPalettes(store: store)
            let customPalettes = custom.all
            InheritableSettingRow(
                title: "Screen Colors",
                key: .dmgPalette,
                defaultValue: ScreenPaletteChoice.builtIn(paletteDefault),
                options: palettes.map { (.builtIn($0), $0.displayName) }
                    + BootPalette.all.map { (.boot($0), $0.displayName) }
                    + customPalettes.map { (.custom($0.id), $0.name) },
                optionImage: { DMGPalettePreview.image(for: ($0.resolved(in: customPalettes) ?? .defaultValue).colors) },
                optionTitle: { choice in
                    if case .builtIn(let palette) = choice { palette.colorName } else { "" }
                },
                optionSubtitle: { choice in
                    if case .builtIn(let palette) = choice { "(\(palette.originDescription))" } else { nil }
                },
                listSections: DMGPaletteGroup.allCases.map { group in
                    SettingOptionSection(
                        title: group.rawValue,
                        values: palettes.filter { group.contains($0) }.map(ScreenPaletteChoice.builtIn)
                    )
                },
                leadingSection: { selection, effective in
                    AnyView(CustomPaletteSection(
                        selection: selection,
                        current: effective.resolved(in: customPalettes) ?? .builtIn(paletteDefault),
                        palettes: custom,
                        onChange: settingsChanged
                    ))
                },
                trailingSection: { selection, _ in AnyView(BootPaletteSection(selection: selection)) },
                explanation: DMGPalette.explanation,
                normalizeValue: { $0.selectionValue },
                reloadToken: settingsRevision,
                context: context
            )
        case .correction:
            EmptyView()
        case .superGameBoy:
            LabeledContent {
                Text("Super Game Boy")
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Screen Colors")
                    Text("Set by the game or the Super Game Boy")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var context: InheritableSettingContext { rowContext(isShort: false) }

    private func rowContext(isShort: Bool) -> InheritableSettingContext {
        InheritableSettingContext(
            scope: scope,
            system: system,
            gameID: gameID,
            buildID: buildID,
            store: store,
            onChange: settingsChanged,
            plus: plus.gate,
            openPlus: { lockedFeature = $0 },
            presetHardware: defaultsHardware(for:),
            isShort: isShort
        )
    }
}

/// The Screen Colors that apply on the hardware games run on.
enum ScreenColorChoices: Equatable {
    case dmg([DMGPalette])
    case correction([ColorCorrection])
    /// The game or the Super Game Boy sets the colors, so there is nothing to choose.
    case superGameBoy

    /// `hardware` is resolved, so Automatic arrives only by mistake, and counts as the Game Boy
    /// Pocket it picks for most games. Where games run on several models, the palettes show when
    /// any of them shows a palette, then Color Correction when any corrects colors.
    init(hardware: [HardwareModel]) {
        if hardware.contains(where: Self.showsPalette) {
            self = .dmg(DMGPalette.selectableCases)
        } else if hardware.contains(where: Self.correctsColors) {
            self = .correction(ColorCorrection.allCases)
        } else {
            self = .superGameBoy
        }
    }

    static func showsPalette(_ model: HardwareModel) -> Bool {
        [.automatic, .gameBoy, .gameBoyPocket].contains(model)
    }

    /// A Game Boy Color, Advance or Player, whose colors are Color Correction.
    static func correctsColors(_ model: HardwareModel) -> Bool {
        [.gameBoyColor, .gameBoyAdvance, .gameBoyPlayer].contains(model)
    }
}

struct InheritableSettingContext {
    let scope: SettingsScope
    let system: GameSystem
    let gameID: UUID?
    let buildID: UUID?
    let store: any SettingsStore
    var onChange: (() -> Void)?
    var plus = PlusGate(isUnlocked: true)
    var openPlus: (PlusRoadmap.Item) -> Void = { _ in }
    /// The model whose preset values a row for one of the preset settings shows.
    var presetHardware: (SettingKey) -> PresetHardware = { _ in PresetHardware(.gameBoyPocket) }
    /// Rows say what they changed from, and nothing while they inherit.
    var isShort = false

    /// A preset setting inherits a preset's value as well as a stored one.
    func edit(_ key: SettingKey) -> ScopedSetting? {
        if GameplayPresetSettings.controlledKeys.contains(key) {
            return try? GameplayPresetSettings(store: store).edit(
                key, at: scope, system: system, gameID: gameID, buildID: buildID, hardware: presetHardware(key)
            )
        }
        return try? SettingsResolver(store: store).edit(
            key: key.rawValue,
            at: scope,
            system: system,
            gameID: gameID,
            buildID: buildID
        )
    }
}

struct SettingOptionSection<Value> {
    var title: String?
    let values: [Value]
    var footer: String?
}

private struct InheritableSettingRow<Value: Codable & Hashable>: View {
    private enum Choice: Hashable {
        case inherit
        case value(Value)
    }

    let title: String
    let key: SettingKey
    let defaultValue: Value
    let options: [(Value, String)]
    var optionImage: ((Value) -> Image)?
    var optionTitle: ((Value) -> String)?
    var optionSubtitle: ((Value) -> String?)?
    var listSections: [SettingOptionSection<Value>]?
    /// Sections before and after `listSections`, given the value chosen here, which they can set, and
    /// the value in effect.
    var leadingSection: ((Binding<Value?>, Value) -> AnyView)?
    var trailingSection: ((Binding<Value?>, Value) -> AnyView)?
    var explanation: String?
    var normalizeValue: (Value) -> Value = { $0 }
    /// Values that need Plus. Without it they're marked Plus, and choosing one opens the Plus screen.
    var needsPlus: (Value) -> Bool = { _ in false }
    /// What plays without Plus in place of a value that needs it, when that isn't the default.
    var valueWithoutPlus: Value?
    var isAvailable: @MainActor (Value) -> Bool = { _ in true }
    var reloadToken = 0
    let context: InheritableSettingContext

    @State private var choice: Choice = .inherit
    @State private var inherited: ResolvedSetting?
    @State private var errorMessage: String?
    @ScaledMetric(relativeTo: .body) private var checkmarkWidth: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var typeSize

    private var plusFeature: PlusRoadmap.Item {
        switch key {
        case .hardwareModel: .model
        case .superGameBoyBorders: .borders
        case .slowMotionAudio: .slowMotion
        case .rewindLength: .rewind
        case .timedStates: .timedStates
        default: .customGameplay
        }
    }

    private var editNeedsPlus: Bool {
        GameplayPresetSettings.controlledKeys.contains(key)
    }

    var body: some View {
        Group {
            if let listSections {
                NavigationLink {
                    selectionList(sections: listSections)
                } label: {
                    rowLabel
                }
            } else {
                Menu {
                    Picker(title, selection: Binding(get: { choice }, set: { choose($0) })) {
                        Text(context.plus.label("\(inheritNote) (\(label(for: inheritedValue)))", needsPlus: editNeedsPlus))
                            .tag(Choice.inherit)
                        ForEach(options.indices, id: \.self) { index in
                            Text(context.plus.label(options[index].1, needsPlus: editNeedsPlus || needsPlus(options[index].0)))
                                .tag(Choice.value(options[index].0))
                                .disabled(!isAvailable(options[index].0))
                        }
                    }
                } label: {
                    rowLabel
                }
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue([label(for: effectiveValue), errorMessage ?? note].compactMap { $0 }.joined(separator: ", "))
        .onAppear(perform: load)
        .onChange(of: reloadToken) { load() }
    }

    private var rowLabel: some View {
        SettingRowLayout {
            VStack(alignment: .leading, spacing: 2) {
                PlusTitle(showsBadge: context.plus.isLocked(editNeedsPlus)
                    || options.contains { context.plus.isLocked(needsPlus($0.0)) }) {
                    Text(title).foregroundStyle(Color.primary)
                }
                if let text = errorMessage ?? note {
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(errorMessage == nil ? Color.secondary : Color.red)
                }
            }
            .multilineTextAlignment(.leading)
        } value: {
            HStack(spacing: 4) {
                Text(context.plus.label(label(for: effectiveValue), needsPlus: needsPlus(effectiveValue)))
                if listSections == nil {
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
            }
            .foregroundStyle(Color.secondary)
            .fixedSize(horizontal: listSections == nil && !typeSize.isAccessibilitySize, vertical: true)
        }
        .contentShape(Rectangle())
    }

    private func selectionList(sections: [SettingOptionSection<Value>]) -> some View {
        Form {
            Section {
                selectionButton(
                    .inherit,
                    title: inheritNote,
                    subtitle: label(for: inheritedValue),
                    value: inheritedValue,
                    locked: context.plus.isLocked(editNeedsPlus)
                )
            }
            leadingSection?(chosen, effectiveValue)
            ForEach(sections.indices, id: \.self) { index in
                Section {
                    ForEach(sections[index].values, id: \.self) { value in
                        selectionButton(
                            .value(value),
                            title: optionTitle?(value) ?? label(for: value),
                            subtitle: optionSubtitle?(value),
                            value: value,
                            locked: context.plus.isLocked(editNeedsPlus || needsPlus(value))
                        )
                    }
                } header: {
                    if let title = sections[index].title {
                        Text(title)
                    }
                } footer: {
                    let notes = [sections[index].footer, index == sections.indices.last ? explanation : nil].compactMap { $0 }
                    if !notes.isEmpty {
                        Text(notes.joined(separator: "\n\n"))
                    }
                }
            }
            trailingSection?(chosen, effectiveValue)
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollOverflowCue()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A locked value is marked Plus, and choosing it opens the Plus screen.
    private func selectionButton(_ selection: Choice, title: String, subtitle: String?, value: Value,
                                 locked: Bool = false) -> some View {
        Button {
            choose(selection)
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    PlusTitle(showsBadge: locked) { Text(title).foregroundStyle(Color.primary) }
                    if let subtitle {
                        Text(subtitle).font(.subheadline).foregroundStyle(Color.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                if let optionImage {
                    optionImage(value)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 48, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.3)))
                        .accessibilityHidden(true)
                }
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                    .opacity(choice == selection ? 1 : 0)
                    .frame(width: checkmarkWidth)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(choice == selection ? .isSelected : [])
        .disabled(selection != .inherit && !isAvailable(value))
    }

    private var inheritedValue: Value {
        normalizeValue(inherited.flatMap { try? $0.decode(Value.self) } ?? defaultValue)
    }

    private var chosen: Binding<Value?> {
        Binding(
            get: { if case .value(let value) = choice { value } else { nil } },
            set: { choose($0.map(Choice.value) ?? .inherit) }
        )
    }

    private var effectiveValue: Value {
        switch choice {
        case .inherit: inheritedValue
        case .value(let value): value
        }
    }

    /// Where the value comes from, under the setting's title. What it overrides shows in the menu,
    /// beside the same words. A Plus value without Plus is kept, and says what plays instead.
    private var note: String? {
        let source: String? = switch choice {
        case .inherit: context.isShort ? nil : inheritNote
        case .value: context.isShort ? "Default is \(label(for: inheritedValue))" : "Set here"
        }
        guard context.plus.isLocked(needsPlus(effectiveValue)) else { return source }
        return [source, "\(label(for: valueWithoutPlus ?? defaultValue)) without Plus"].compactMap { $0 }.joined(separator: ". ")
    }

    /// A preset setting changed by hand needs Plus; without it, choosing anything opens the Plus
    /// screen and saves nothing. A value that needs Plus does the same.
    private func choose(_ newChoice: Choice) {
        if context.plus.isLocked(editNeedsPlus) {
            context.openPlus(plusFeature)
            return
        }
        if case .value(let value) = newChoice, !isAvailable(value) { return }
        if case .value(let value) = newChoice, context.plus.isLocked(needsPlus(value)) {
            context.openPlus(plusFeature)
        } else {
            save(newChoice)
        }
    }

    /// "Default" when no level above sets the value, since there is nothing to inherit then;
    /// otherwise the level it comes from, and the preset chosen there when that gives it.
    private var inheritNote: String {
        guard let inherited else { return "Default" }
        guard let preset = inherited.preset else { return "From \(sourceName(inherited.source))" }
        return inherited.source == context.scope
            ? "From \(preset.displayName)"
            : "From \(preset.displayName) in \(sourceName(inherited.source))"
    }

    private func label(for value: Value) -> String {
        options.first { $0.0 == value }?.1 ?? String(describing: value)
    }

    private func sourceName(_ source: SettingsScope?) -> String {
        switch source {
        case nil: "the default"
        case .app: "App Settings"
        case .system(.gameBoyColor): "Game Boy Color settings"
        case .system(.gameBoyAdvance): "Game Boy Advance settings"
        case .system: "Game Boy settings"
        case .game: "this Game"
        case .build: "this Build"
        }
    }

    private func load() {
        guard let setting = context.edit(key) else { return }
        inherited = setting.inherited
        if let json = setting.overrideJSON, let value = try? JSONDecoder().decode(Value.self, from: Data(json.utf8)) {
            choice = .value(normalizeValue(value))
        } else {
            choice = .inherit
        }
    }

    private func save(_ newChoice: Choice) {
        do {
            switch newChoice {
            case .inherit:
                try context.store.removeValue(key: key.rawValue, scope: context.scope)
            case .value(let value):
                try context.store.set(value, key: key.rawValue, scope: context.scope)
            }
            choice = newChoice
            errorMessage = nil
            context.onChange?()
        } catch {
            errorMessage = "Could not save the setting: \(error.localizedDescription)"
        }
    }
}
