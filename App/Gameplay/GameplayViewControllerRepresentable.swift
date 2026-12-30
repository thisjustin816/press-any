import EmulatorDomain
import GameplayInput
import SwiftUI

struct GameplayViewControllerRepresentable: UIViewControllerRepresentable {
    let runtime: any GameplayRuntime
    let autoResumePolicy: AutoResumePolicy
    var saveStateSlots: SaveStateSlots = .off
    var nameNewStates: Bool = false
    let launchMessage: String?
    let firstFrameClock: UInt64?
    let display: GameplayDisplaySettings
    let controllerTheme: ControllerTheme
    let tapGameForMenu: Bool
    let holdGameToRewind: Bool
    let soundMode: SoundMode
    let hidesTouchControlsWithController: Bool
    let touchHaptics: TouchHaptics
    let controllerShortcuts: ControllerShortcuts
    let controllerMonitor: PhysicalControllerMonitor
    /// A sheet is open over the game, which pauses it.
    var isCoveredBySheet = false
    /// Set once to close the game the normal way, saving first.
    var closeRequested = false
    /// Goes up each time Edit Layout is chosen in the settings over the game.
    var layoutEditRequests = 0
    let onClose: () -> Void
    var onAddToLibrary: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenCheats: (() -> Void)?
    var customLayouts = CustomLayouts()
    var onCustomLayoutsChange: ((CustomLayouts) throws -> Void)?
    var artworkTarget: GameplayArtworkTarget?
    var prints: GameplayPrints?
    var recordings: GameplayRecordings?
    var screenshots: GameplayScreenshots?
    var gameName: String?
    var makeCapturesView: (() -> AnyView)?
    var linkCable: GameplayLinkCable?
    var linkInvitations: LinkInvitations?
    var startsInFastForward = false
    var launchState: ChosenState?
    var rememberedColors: RememberedControllerColors?
    var plus: PlusStore?

    func makeUIViewController(context: Context) -> GameplayViewController {
        let controller = GameplayViewController(
            runtime: runtime,
            autoResumePolicy: autoResumePolicy,
            saveStateSlots: saveStateSlots,
            nameNewStates: nameNewStates,
            launchMessage: launchMessage,
            firstFrameClock: firstFrameClock,
            controlStyle: display.controlStyle,
            console: display.console,
            orientation: display.orientation,
            screenScaling: display.screenScaling,
            lcdFilter: display.lcdFilter,
            colorCorrection: display.colorCorrection,
            dmgPalette: display.dmgPalette,
            hardware: display.hardware,
            advanceColors: display.advanceColors,
            frameBlending: display.frameBlending,
            buttonBounce: display.buttonBounce,
            audioFilter: display.audioFilter,
            superGameBoyBorders: display.superGameBoyBorders,
            fastForwardSpeed: display.fastForwardSpeed,
            fastForwardAudio: display.fastForwardAudio,
            slowMotionAudio: display.slowMotionAudio,
            rewindLength: display.rewindLength,
            holdGameToRewind: holdGameToRewind,
            controllerTheme: controllerTheme,
            tapGameForMenu: tapGameForMenu,
            soundMode: soundMode,
            hidesTouchControlsWithController: hidesTouchControlsWithController,
            touchHaptics: touchHaptics,
            controllerShortcuts: controllerShortcuts,
            controllerMonitor: controllerMonitor,
            camera: display.camera
        )
        controller.onClose = onClose
        controller.onAddToLibrary = onAddToLibrary
        controller.onOpenSettings = onOpenSettings
        controller.onOpenCheats = onOpenCheats
        controller.customLayouts = customLayouts
        controller.onCustomLayoutsChange = onCustomLayoutsChange
        controller.artworkTarget = artworkTarget
        controller.prints = prints
        controller.recordings = recordings
        controller.screenshots = screenshots
        controller.gameName = gameName
        controller.makeCapturesView = makeCapturesView
        controller.linkCable = linkCable
        controller.linkInvitations = linkInvitations
        controller.startsInFastForward = startsInFastForward
        controller.launchState = launchState
        controller.rememberedColors = rememberedColors
        controller.plus = plus
        context.coordinator.layoutEdits = layoutEditRequests
        return controller
    }

    func updateUIViewController(_ uiViewController: GameplayViewController, context: Context) {
        uiViewController.saveStateSlots = saveStateSlots
        uiViewController.nameNewStates = nameNewStates
        uiViewController.setCoveredBySheet(isCoveredBySheet)
        uiViewController.applyDisplaySettings(
            controlStyle: display.controlStyle,
            orientation: display.orientation,
            screenScaling: display.screenScaling,
            lcdFilter: display.lcdFilter,
            colorCorrection: display.colorCorrection,
            dmgPalette: display.dmgPalette,
            hardware: display.hardware,
            advanceColors: display.advanceColors,
            frameBlending: display.frameBlending,
            buttonBounce: display.buttonBounce,
            audioFilter: display.audioFilter,
            superGameBoyBorders: display.superGameBoyBorders,
            fastForwardSpeed: display.fastForwardSpeed,
            fastForwardAudio: display.fastForwardAudio,
            slowMotionAudio: display.slowMotionAudio,
            rewindLength: display.rewindLength
        )
        uiViewController.applyCameraSetting(display.camera)
        uiViewController.applySoundMode(soundMode)
        if context.coordinator.layoutEdits != layoutEditRequests {
            context.coordinator.layoutEdits = layoutEditRequests
            uiViewController.editLayout()
        }
        // Updates repeat, and a close that fails to save waits on the player, so ask only once.
        if closeRequested, !context.coordinator.closeSent {
            context.coordinator.closeSent = true
            uiViewController.requestClose()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var closeSent = false
        var layoutEdits = 0
    }
}
