import EmulatorApplication
import EmulatorDomain
import Foundation
import GameplayInput
import SwiftUI

/// Reads and writes settings at the app scope for the pages under App Settings.
struct AppSettingsStorage {
    let store: any SettingsStore

    func value<T: Decodable>(_ type: T.Type, _ key: SettingKey) -> T? {
        guard let json = try? store.valueJSON(key: key.rawValue, scope: .app) else { return nil }
        return try? JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// Saves the value, returning the message to show when it can't be saved.
    func save(_ value: some Encodable, _ key: SettingKey) -> String? {
        do {
            try store.set(value, key: key.rawValue, scope: .app)
            return nil
        } catch {
            return "Could not save the setting: \(error.localizedDescription)"
        }
    }
}

/// How the game is controlled, by touch or with a controller.
struct ControlsSettingsPage: View {
    private let storage: AppSettingsStorage
    @ObservedObject private var plus: PlusStore

    @State private var lockedFeature: PlusRoadmap.Item?
    @State private var controllerLayout: TouchControlStyle
    @State private var controllerTheme: ControllerTheme
    @State private var touchHaptics: TouchHaptics
    @State private var tapGameForMenu: Bool
    @State private var holdGameToRewind: Bool
    @State private var hidesTouchControlsWithController: Bool
    @State private var errorMessage: String?

    init(storage: AppSettingsStorage, plus: PlusStore) {
        self.storage = storage
        _plus = ObservedObject(wrappedValue: plus)
        _holdGameToRewind = State(initialValue: storage.value(Bool.self, .holdGameToRewind) ?? false)
        _controllerLayout = State(initialValue: storage.value(TouchControlStyle.self, .controllerLayout) ?? .gameBoy)
        _controllerTheme = State(initialValue: storage.value(ControllerTheme.self, .controllerTheme) ?? .matchSystem)
        _touchHaptics = State(initialValue: storage.value(TouchHaptics.self, .touchHaptics) ?? .light)
        _tapGameForMenu = State(initialValue: storage.value(Bool.self, .tapGameForMenu) ?? false)
        _hidesTouchControlsWithController = State(
            initialValue: storage.value(Bool.self, .hideTouchControlsWithController) ?? true
        )
    }

    var body: some View {
        Form {
            Section {
                Picker("Controller Layout", selection: Binding(get: { controllerLayout }, set: { value in
                    guard ControllerLayoutAvailability.isAvailable(value) else { return }
                    controllerLayout = value
                })) {
                    Text("Game Boy").tag(TouchControlStyle.gameBoy)
                    Text("Playtiles").tag(TouchControlStyle.playtiles)
                        .disabled(!ControllerLayoutAvailability.supportsPlaytiles)
                }
                Picker("Controller Theme", selection: $controllerTheme) {
                    Text("Match System").tag(ControllerTheme.matchSystem)
                    Text("Classic").tag(ControllerTheme.classic)
                    Text("Dark").tag(ControllerTheme.dark)
                }
            } footer: {
                Text("Game Boy puts the controls where they are on an original Game Boy, at its size. Playtiles fits one tile in portrait or two sideways tiles in landscape, with both D-pads at the top. Match System uses Classic in Light Mode and Dark in Dark Mode. To move the Game Boy layout’s buttons and resize the screen, open a game, then choose Settings and Edit Layout in the game menu.")
                if !ControllerLayoutAvailability.supportsPlaytiles {
                    Text(ControllerLayoutAvailability.unavailableMessage)
                }
            }

            Section {
                Picker("Touch Haptics", selection: $touchHaptics) {
                    Text("Off").tag(TouchHaptics.off)
                    Text("Light").tag(TouchHaptics.light)
                    Text("Medium").tag(TouchHaptics.medium)
                }
                Toggle("Tap Game for Menu", isOn: $tapGameForMenu)
                holdGameToRewindControl
            } header: {
                Text("Touch")
            } footer: {
                Text("Touch Haptics is how the on-screen buttons tap back when pressed. Off also silences the taps the library gives as you select items or when something fails. Tap Game for Menu lets a tap on the game open the menu, as the \(AppBrand.displayName) button does. Hold Game to Rewind lets you hold the game to go back.")
            }

            Section {
                Toggle("Hide Touch Controls", isOn: $hidesTouchControlsWithController)
                NavigationLink("Shortcuts") { ControllerShortcutsPage(storage: storage) }
                    .accessibilityIdentifier("controllerShortcuts")
            } header: {
                Text("With a Controller")
            } footer: {
                Text("A touch on the screen brings them back until the controller’s next button press. Haptics stay off while a controller is in use. Shortcuts save, load and fast forward from the controller’s spare buttons.")
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Controls")
        .navigationBarTitleDisplayMode(.inline)
        .plusSheet(feature: $lockedFeature, store: plus)
        .onChange(of: holdGameToRewind) { _, newValue in save(newValue, .holdGameToRewind) }
        .onChange(of: controllerLayout) { _, newValue in save(newValue, .controllerLayout) }
        .onChange(of: controllerTheme) { _, newValue in save(newValue, .controllerTheme) }
        .onChange(of: touchHaptics) { _, newValue in save(newValue, .touchHaptics) }
        .onChange(of: tapGameForMenu) { _, newValue in save(newValue, .tapGameForMenu) }
        .onChange(of: hidesTouchControlsWithController) { _, newValue in save(newValue, .hideTouchControlsWithController) }
    }

    /// Without Plus the toggle shows off, and turning it on opens the Plus screen. The stored choice is
    /// left alone for when Plus returns, and the same goes for Tap Game for Menu, which takes the
    /// picture's touches.
    private var holdGameToRewindControl: some View {
        Toggle(isOn: Binding(get: { plus.isUnlocked && holdGameToRewind && !tapGameForMenu }, set: { choice in
            plus.gate.choose(choice, needsPlus: true, openPlus: { lockedFeature = .rewind }, apply: { holdGameToRewind = $0 })
        })) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Hold Game to Rewind")
                    if !plus.isUnlocked { PlusBadge() }
                }
                if tapGameForMenu {
                    Text("Turn off Tap Game for Menu to use this")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(tapGameForMenu)
        .accessibilityLabel("Hold Game to Rewind")
        .accessibilityHint(tapGameForMenu ? "Turn off Tap Game for Menu to use this" : "")
    }

    private func save(_ value: some Encodable, _ key: SettingKey) {
        errorMessage = storage.save(value, key)
    }
}

/// What a controller's spare buttons do in a game.
struct ControllerShortcutsPage: View {
    private let storage: AppSettingsStorage

    @State private var shortcuts: ControllerShortcuts
    @State private var errorMessage: String?

    init(storage: AppSettingsStorage) {
        self.storage = storage
        _shortcuts = State(initialValue: storage.value(ControllerShortcuts.self, .controllerShortcuts) ?? .init())
    }

    var body: some View {
        Form {
            Section {
                ForEach([ControllerShortcutButton.rightTrigger, .leftStick, .rightStick], id: \.self, content: picker)
            } footer: {
                Text("Hold to Fast Forward runs fast until you let go. Quick Save and Quick Load use the same state as the game menu.")
            }
            Section {
                ForEach([ControllerShortcutButton.leftShoulder, .rightShoulder], id: \.self, content: picker)
            } footer: {
                Text("The shoulder buttons play as L and R in Game Boy Advance games, so their shortcuts work only in Game Boy and Game Boy Color games.")
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Controller Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: shortcuts) { _, newValue in errorMessage = storage.save(newValue, .controllerShortcuts) }
    }

    private func picker(_ button: ControllerShortcutButton) -> some View {
        Picker(button.displayName, selection: $shortcuts[button]) {
            ForEach(ControllerShortcut.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
    }
}

private extension ControllerShortcutButton {
    var displayName: String {
        switch self {
        case .leftShoulder: "Left Shoulder"
        case .rightShoulder: "Right Shoulder"
        case .rightTrigger: "Right Trigger"
        case .leftStick: "Left Stick Press"
        case .rightStick: "Right Stick Press"
        }
    }
}

private extension ControllerShortcut {
    var displayName: String {
        switch self {
        case .none: "None"
        case .holdFastForward: "Hold to Fast Forward"
        case .fastForward: "Toggle Fast Forward"
        case .quickSave: "Quick Save"
        case .quickLoad: "Quick Load"
        }
    }
}

/// How the game picture is placed. The picture's look depends on the hardware, so the Gameplay
/// preset and its settings live in each system's settings.
struct DisplaySettingsPage: View {
    private let storage: AppSettingsStorage
    @ObservedObject private var plus: PlusStore

    @State private var lockedFeature: PlusRoadmap.Item?
    @State private var orientation: ScreenOrientation
    @State private var screenScaling: ScreenScaling
    @State private var superGameBoyBorders: Bool
    @State private var errorMessage: String?

    init(storage: AppSettingsStorage, plus: PlusStore) {
        self.storage = storage
        _plus = ObservedObject(wrappedValue: plus)
        _superGameBoyBorders = State(initialValue: storage.value(Bool.self, .superGameBoyBorders) ?? false)
        _orientation = State(initialValue: storage.value(ScreenOrientation.self, .orientation) ?? .automatic)
        _screenScaling = State(initialValue: storage.value(ScreenScaling.self, .screenScaling) ?? .integer)
    }

    static let effectsFooter = "Display filters, frame blending and screen colors are part of each system's Gameplay settings, since they depend on the hardware a game runs on."

    var body: some View {
        Form {
            Section {
                Picker("Orientation", selection: $orientation) {
                    Text("Automatic").tag(ScreenOrientation.automatic)
                    Text("Portrait").tag(ScreenOrientation.portrait)
                    Text("Landscape").tag(ScreenOrientation.landscape)
                }
            } footer: {
                Text("Automatic turns games with the phone, within its rotation lock. Playtiles uses two sideways tiles in landscape. The library and sheets stay in portrait.")
            }

            Section {
                Picker("Screen Scaling", selection: $screenScaling) {
                    Text("Integer").tag(ScreenScaling.integer)
                    Text("Fill").tag(ScreenScaling.fill)
                }
            } footer: {
                Text("Integer keeps every pixel the same size. Fill makes the game as large as its frame, with pixel edges smoothed. " + Self.effectsFooter)
            }

            Section {
                bordersControl
            } footer: {
                Text(ScopedSettingsView.bordersExplanation)
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Display")
        .navigationBarTitleDisplayMode(.inline)
        .plusSheet(feature: $lockedFeature, store: plus)
        .onChange(of: superGameBoyBorders) { _, newValue in save(newValue, .superGameBoyBorders) }
        .onChange(of: orientation) { _, newValue in save(newValue, .orientation) }
        .onChange(of: screenScaling) { _, newValue in save(newValue, .screenScaling) }
    }

    /// Without Plus the toggle shows off, and turning it on opens the Plus screen. The stored choice
    /// is left alone for when Plus returns.
    private var bordersControl: some View {
        Toggle(isOn: Binding(get: { plus.isUnlocked && superGameBoyBorders }, set: { choice in
            plus.gate.choose(choice, needsPlus: true, openPlus: { lockedFeature = .borders }, apply: { superGameBoyBorders = $0 })
        })) {
            HStack(spacing: 6) {
                Text("Super Game Boy Borders")
                if !plus.isUnlocked { PlusBadge() }
            }
        }
        .accessibilityLabel("Super Game Boy Borders")
    }

    private func save(_ value: some Encodable, _ key: SettingKey) {
        errorMessage = storage.save(value, key)
    }
}

/// Sound, speed and how games start and pick up again.
struct PlayingSettingsPage: View {
    private let storage: AppSettingsStorage
    @ObservedObject private var plus: PlusStore

    @State private var lockedFeature: PlusRoadmap.Item?

    @State private var soundMode: SoundMode
    @State private var fastForwardSpeed: FastForwardSpeed
    @State private var fastForwardAudio: FastForwardAudio
    @State private var slowMotionAudio: SlowMotionAudio
    @State private var rewindLength: RewindLength
    @State private var autoResumePolicy: AutoResumePolicy
    @State private var skipBootAnimation: Bool
    @State private var saveStateSlots: SaveStateSlots
    @State private var nameNewStates: Bool
    @State private var keepSaveStates: KeepSaveStates
    @State private var keepAutoStates: KeepAutoStates
    @State private var keepPrints: KeepPrints
    @State private var timedStates: TimedStates
    @State private var hardwareModel: HardwareModel
    @State private var gameBoyCamera: GameBoyCamera
    @State private var errorMessage: String?

    init(storage: AppSettingsStorage, plus: PlusStore) {
        self.storage = storage
        _plus = ObservedObject(wrappedValue: plus)
        _saveStateSlots = State(initialValue: storage.value(SaveStateSlots.self, .saveStateSlots) ?? .off)
        _nameNewStates = State(initialValue: storage.value(Bool.self, .nameNewStates) ?? false)
        _keepSaveStates = State(initialValue: storage.value(KeepSaveStates.self, .keepSaveStates) ?? .all)
        _keepAutoStates = State(initialValue: storage.value(KeepAutoStates.self, .keepAutoStates) ?? .five)
        _keepPrints = State(initialValue: storage.value(KeepPrints.self, .keepPrints) ?? .defaultValue)
        _timedStates = State(initialValue: storage.value(TimedStates.self, .timedStates) ?? .off)
        _soundMode = State(initialValue: storage.value(SoundMode.self, .soundMode) ?? .followSilentSwitch)
        _fastForwardSpeed = State(initialValue: storage.value(FastForwardSpeed.self, .fastForwardSpeed) ?? .x2)
        _fastForwardAudio = State(initialValue: storage.value(FastForwardAudio.self, .fastForwardAudio) ?? .muted)
        _slowMotionAudio = State(initialValue: storage.value(SlowMotionAudio.self, .slowMotionAudio) ?? .muted)
        _rewindLength = State(initialValue: storage.value(RewindLength.self, .rewindLength) ?? .defaultValue)
        _autoResumePolicy = State(initialValue: storage.value(AutoResumePolicy.self, .autoResumePolicy) ?? .always)
        _skipBootAnimation = State(initialValue: storage.value(Bool.self, .skipBootAnimation) ?? false)
        _hardwareModel = State(initialValue: storage.value(HardwareModel.self, .hardwareModel) ?? .automatic)
        _gameBoyCamera = State(initialValue: storage.value(GameBoyCamera.self, .gameBoyCamera) ?? .defaultValue)
    }

    var body: some View {
        Form {
            Section {
                Picker("Sound", selection: $soundMode) {
                    ForEach(SoundMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            } footer: {
                Text("Game sound plays alongside music from other apps. Settings in the game menu changes this too.")
            }

            Section {
                Picker("Speed", selection: $fastForwardSpeed) {
                    ForEach(FastForwardSpeed.allCases, id: \.self) { speed in
                        Text(speed.displayName).tag(speed)
                    }
                }
                Picker("Audio", selection: $fastForwardAudio) {
                    ForEach(FastForwardAudio.allCases, id: \.self) { audio in
                        Text(audio.displayName).tag(audio)
                    }
                }
            } header: {
                Text("Fast Forward")
            } footer: {
                Text("Unlimited runs as fast as your phone can. Muted is silent while Fast Forward runs; Accelerated plays the sound sped up with the game, up to 4×, and faster speeds stay muted.")
            }

            Section {
                plusPicker("Audio", feature: .slowMotion, selection: $slowMotionAudio, shown: plus.gate.isLocked(slowMotionAudio.needsPlus) ? .muted : slowMotionAudio,
                           choices: SlowMotionAudio.allCases, needsPlus: \.needsPlus, name: \.displayName)
            } header: {
                Text("Slow Motion")
            } footer: {
                Text((plus.isUnlocked ? "The" : "With \(PlusProduct.name), the") + " game menu’s Speed slows a game to 0.25×, 0.5× or 0.75×. Muted is silent while it does; Slowed plays the sound slowed down with the game.")
            }

            Section {
                plusPicker("Length", feature: .rewind, selection: $rewindLength, shown: plus.gate.rewindLength(rewindLength),
                           choices: RewindLength.allCases, needsPlus: \.needsPlus, name: \.displayName)
            } header: {
                Text("Rewind")
            } footer: {
                Text("How far back a game can go. " + (plus.isUnlocked ? "Pause" : "With \(PlusProduct.name), pause") + " and hold Rewind beside Resume, or hold the left trigger on a controller. Some games keep less than the longest lengths.")
            }

            Section {
                Picker("Resume Games", selection: $autoResumePolicy) {
                    Text("Always").tag(AutoResumePolicy.always)
                    Text("Ask").tag(AutoResumePolicy.ask)
                    Text("Never").tag(AutoResumePolicy.never)
                }
                Toggle("Skip Boot Logo", isOn: $skipBootAnimation)
            } footer: {
                Text("Resume Games picks up where you left off when you open a game again or return to the app. Skip Boot Logo opens library games on the game; Quick Play always skips it.")
            }

            Section {
                hardwareModelControl
            } footer: {
                Text(HardwareModel.settingSummary + " Quick Play always uses Automatic.")
            }

            Section {
                Picker("Camera", selection: $gameBoyCamera) {
                    ForEach(GameBoyCamera.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            } header: {
                Text("Game Boy Camera")
            } footer: {
                Text(GameBoyCamera.explanation + " The game menu changes it until the game closes.")
            }

            Section {
                keepCountControl(
                    "Keep Prints", feature: .printHistory, selection: $keepPrints, choices: KeepPrints.allCases, name: { $0.displayName },
                    kept: plus.gate.keptPrints(keepPrints), isLocked: plus.gate.isLocked(keepPrints.needsPlus)
                )
            } header: {
                Text("Game Boy Printer")
            } footer: {
                Text(Self.printerFooter(plus.gate))
            }

            Section {
                Picker("Slots", selection: $saveStateSlots) {
                    ForEach(SaveStateSlots.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle("Name New States", isOn: $nameNewStates)
                Picker("Keep Save States", selection: $keepSaveStates) {
                    ForEach(KeepSaveStates.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                keepCountControl(
                    "Keep Auto States", feature: .autoStateHistory, selection: $keepAutoStates, choices: KeepAutoStates.allCases, name: { $0.displayName },
                    kept: plus.gate.keptAutoStates(keepAutoStates), isLocked: plus.gate.isLocked(keepAutoStates.needsPlus)
                )
                timedStatesControl
            } header: {
                Text("Save States")
            } footer: {
                Text(Self.saveStatesFooter(plus.gate))
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Playing")
        .navigationBarTitleDisplayMode(.inline)
        .plusSheet(feature: $lockedFeature, store: plus)
        .onChange(of: saveStateSlots) { _, newValue in save(newValue, .saveStateSlots) }
        .onChange(of: nameNewStates) { _, newValue in save(newValue, .nameNewStates) }
        .onChange(of: keepSaveStates) { _, newValue in save(newValue, .keepSaveStates) }
        .onChange(of: keepAutoStates) { _, newValue in save(newValue, .keepAutoStates) }
        .onChange(of: keepPrints) { _, newValue in save(newValue, .keepPrints) }
        .onChange(of: timedStates) { _, newValue in save(newValue, .timedStates) }
        .onChange(of: soundMode) { _, newValue in save(newValue, .soundMode) }
        .onChange(of: fastForwardSpeed) { _, newValue in save(newValue, .fastForwardSpeed) }
        .onChange(of: fastForwardAudio) { _, newValue in save(newValue, .fastForwardAudio) }
        .onChange(of: slowMotionAudio) { _, newValue in save(newValue, .slowMotionAudio) }
        .onChange(of: rewindLength) { _, newValue in save(newValue, .rewindLength) }
        .onChange(of: autoResumePolicy) { _, newValue in save(newValue, .autoResumePolicy) }
        .onChange(of: skipBootAnimation) { _, newValue in save(newValue, .skipBootAnimation) }
        .onChange(of: hardwareModel) { _, newValue in save(newValue, .hardwareModel) }
        .onChange(of: gameBoyCamera) { _, newValue in save(newValue, .gameBoyCamera) }
    }

    /// Without Plus the row shows Automatic, which games play on, and each other model is marked
    /// Plus and opens the Plus screen. The stored choice is left alone for when Plus returns.
    private var shownHardwareModel: HardwareModel {
        plus.gate.isLocked(hardwareModel.needsPlus) ? .automatic : hardwareModel
    }

    private var hardwareModelControl: some View {
        NavigationLink {
            hardwareModelList
        } label: {
            HStack(spacing: 6) {
                Text("Model")
                if !plus.isUnlocked { PlusBadge() }
                Spacer(minLength: 12)
                Text(shownHardwareModel.displayName)
                    .foregroundStyle(Color.secondary)
            }
        }
        .accessibilityLabel("Model")
        .accessibilityValue(shownHardwareModel.displayName)
    }

    /// Automatic on its own, then each console's models.
    private var hardwareModelList: some View {
        Form {
            Section {
                hardwareModelButton(.automatic)
            }
            ForEach(HardwareConsole.allCases, id: \.self) { console in
                Section {
                    ForEach(console.models, id: \.self) { hardwareModelButton($0) }
                } header: {
                    Text(console.displayName)
                } footer: {
                    if console == HardwareConsole.allCases.last {
                        Text(plus.isUnlocked
                             ? HardwareModel.settingExplanation + " Quick Play always uses Automatic."
                             : HardwareModel.lockedExplanation)
                    }
                }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Model")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func hardwareModelButton(_ model: HardwareModel) -> some View {
        let locked = plus.gate.isLocked(model.needsPlus)
        let selected = model == shownHardwareModel
        return Button {
            if locked {
                lockedFeature = .model
            } else {
                hardwareModel = model
            }
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName)
                        .foregroundStyle(Color.primary)
                    if model == .automatic {
                        Text(HardwareModel.automaticSummary)
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 12)
                if locked {
                    PlusBadge()
                }
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A number to keep whose every choice needs Plus. Without Plus the row shows the number kept
    /// instead, and each choice opens the Plus screen. The stored choice is left alone for when
    /// Plus returns.
    @ViewBuilder private func keepCountControl<Choice: Hashable>(
        _ title: String, feature: PlusRoadmap.Item, selection: Binding<Choice>, choices: [Choice], name: @escaping (Choice) -> String,
        kept: Int, isLocked: Bool
    ) -> some View {
        if isLocked {
            Menu {
                ForEach(choices, id: \.self) { choice in
                    Button(plus.gate.label(name(choice), needsPlus: true)) { lockedFeature = feature }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .foregroundStyle(Color.primary)
                    PlusBadge()
                    Spacer()
                    Text(String(kept))
                        .foregroundStyle(Color.secondary)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue("\(kept), Plus feature")
        } else {
            Picker(title, selection: selection) {
                ForEach(choices, id: \.self) { Text(name($0)).tag($0) }
            }
        }
    }

    private var timedStatesControl: some View {
        plusPicker("Timed States", feature: .timedStates, selection: $timedStates, shown: plus.gate.timedStates(timedStates),
                   choices: TimedStates.allCases, needsPlus: \.needsPlus, name: \.displayName)
    }

    /// A setting some of whose choices need Plus. It shows what plays now, and without Plus those
    /// choices open the Plus screen and leave the stored one alone.
    private func plusPicker<Choice: Hashable>(
        _ title: String, feature: PlusRoadmap.Item, selection: Binding<Choice>, shown: Choice, choices: [Choice],
        needsPlus: @escaping (Choice) -> Bool, name: @escaping (Choice) -> String
    ) -> some View {
        Picker(selection: Binding(get: { shown }, set: { choice in
            plus.gate.choose(choice, needsPlus: needsPlus(choice), openPlus: { lockedFeature = feature },
                             apply: { selection.wrappedValue = $0 })
        })) {
            ForEach(choices, id: \.self) { choice in
                Text(plus.gate.label(name(choice), needsPlus: needsPlus(choice))).tag(choice)
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                if !plus.isUnlocked { PlusBadge() }
            }
        }
        .accessibilityLabel(title)
    }

    static func saveStatesFooter(_ gate: PlusGate) -> String {
        let cleanup = "Pinned states are never cleaned up. Cleaned-up save states go to Recently Deleted. Auto States are removed permanently. Changes apply after the next save of that kind. Timed States uses running play time. Pausing restarts its interval."
        guard gate.isLocked(KeepAutoStates.five.needsPlus) else { return cleanup }
        return "Without Plus, \(AppBrand.displayName) keeps your latest Auto State. " + cleanup
    }

    static func printerFooter(_ gate: PlusGate) -> String {
        let cleanup = "Keep Prints is how many prints and screenshots, counted together, each Game keeps in its Captures. After the next one, older ones go to Recently Deleted. Pinned ones are never cleaned up."
        guard gate.isLocked(KeepPrints.defaultValue.needsPlus) else { return cleanup }
        return "Without Plus, each Game keeps its latest \(KeepPrints.withoutHistory) prints and screenshots. " + cleanup
    }

    private func save(_ value: some Encodable, _ key: SettingKey) {
        errorMessage = storage.save(value, key)
    }
}
