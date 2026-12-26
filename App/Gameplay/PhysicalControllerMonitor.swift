import Combine
import EmulationCore
import GameController
import GameplayInput
import UIKit

@MainActor
final class PhysicalControllerMonitor: ObservableObject {
    var onMenuChanged: ((Bool) -> Void)?
    /// A button with no part in play or shortcuts was pressed.
    var onAuxiliaryButtonPressed: (() -> Void)?
    /// A button that only shortcuts use was pressed or let go. The shoulders arrive as L and R in
    /// `onInputChanged`, since a Game Boy Advance game plays with them.
    var onShortcutButtonChanged: ((ControllerShortcutButton, Bool) -> Void)?
    /// The left trigger was pressed or let go.
    var onLeftTriggerChanged: ((Bool) -> Void)?
    var onInputChanged: ((EmulatorInputState) -> Void)?
    var onConnectionChanged: ((Bool) -> Void)?
    var onUnexpectedDisconnect: (() -> Void)?

    @Published private(set) var activeController: GCController?
    private let connectedControllers: () -> [GCController]

    /// Whether a controller drives the game, so the touch controls hide.
    var isConnected: Bool { activeController != nil || ScreenshotScene.simulatesGamepad }
    // Written only during init and read only in deinit, which runs once nothing else can reach
    // the monitor, so the nonisolated deinit can remove the observers without a hop.
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(connectedControllers: @escaping () -> [GCController] = { GCController.controllers() }) {
        self.connectedControllers = connectedControllers
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] note in
            // queue: .main delivers on the main thread, so the controller never crosses threads.
            nonisolated(unsafe) let controller = note.object as? GCController
            MainActor.assumeIsolated {
                guard let controller else { return }
                self?.activate(controller)
            }
        })
        observers.append(center.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] note in
            nonisolated(unsafe) let controller = note.object as? GCController
            MainActor.assumeIsolated {
                guard let self, let controller else { return }
                self.handleDisconnect(controller)
            }
        })

        if let controller = connectedControllers().first {
            activate(controller)
        }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func selectPlayerOne(_ controller: GCController) {
        activate(controller)
    }

    private func activate(_ controller: GCController) {
        // Screenshot runs decide for themselves whether a controller is connected.
        if ScreenshotScene.current != nil {
            ScreenshotScene.log("Ignoring controller: \(controller.vendorName ?? "unnamed")")
            return
        }
        activeController = controller
        releaseButtons()
        installHandlers(on: controller)
        onConnectionChanged?(true)
        publish(from: controller)
    }

    private func handleDisconnect(_ controller: GCController) {
        guard activeController === controller else { return }
        activeController = nil
        releaseButtons()
        onInputChanged?(.init())
        onConnectionChanged?(false)
        onUnexpectedDisconnect?()

        if let replacement = connectedControllers().first(where: { $0 !== controller }) {
            activate(replacement)
        }
    }

    private func releaseButtons() {
        onMenuChanged?(false)
        onLeftTriggerChanged?(false)
        for button in Self.shortcutButtons { onShortcutButtonChanged?(button, false) }
    }

    private static let shortcutButtons: [ControllerShortcutButton] = [.rightTrigger, .leftStick, .rightStick]

    private static func input(_ button: ControllerShortcutButton, on pad: GCExtendedGamepad) -> GCControllerButtonInput? {
        switch button {
        case .leftShoulder: pad.leftShoulder
        case .rightShoulder: pad.rightShoulder
        case .rightTrigger: pad.rightTrigger
        case .leftStick: pad.leftThumbstickButton
        case .rightStick: pad.rightThumbstickButton
        }
    }

    private func installHandlers(on controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        let mappedButtons = Set([pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY, pad.buttonMenu,
                                 pad.leftShoulder, pad.rightShoulder, pad.leftTrigger]
            + [pad.buttonOptions].compactMap { $0 } + Self.shortcutButtons.compactMap { Self.input($0, on: pad) })
        let directionalButtons = Set(pad.allDpads.flatMap { [$0.up, $0.down, $0.left, $0.right] })
        for button in pad.allButtons.subtracting(mappedButtons).subtracting(directionalButtons) {
            button.pressedChangedHandler = { [weak self, weak controller] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    guard let self, let controller, self.activeController === controller else { return }
                    self.onAuxiliaryButtonPressed?()
                }
            }
        }
        pad.buttonMenu.pressedChangedHandler = { [weak self, weak controller] _, _, pressed in
            Task { @MainActor in
                guard let self, let controller, self.activeController === controller else { return }
                self.onMenuChanged?(pressed)
            }
        }
        pad.leftTrigger.pressedChangedHandler = { [weak self, weak controller] _, _, pressed in
            Task { @MainActor in
                guard let self, let controller, self.activeController === controller else { return }
                self.onLeftTriggerChanged?(pressed)
            }
        }
        for shortcut in Self.shortcutButtons {
            Self.input(shortcut, on: pad)?.pressedChangedHandler = { [weak self, weak controller] _, _, pressed in
                Task { @MainActor in
                    guard let self, let controller, self.activeController === controller else { return }
                    self.onShortcutButtonChanged?(shortcut, pressed)
                }
            }
        }
        pad.valueChangedHandler = { [weak self, weak controller] _, _ in
            guard let self, let controller else { return }
            Task { @MainActor in self.publish(from: controller) }
        }
    }

    private func publish(from controller: GCController) {
        guard activeController === controller, let pad = controller.extendedGamepad else { return }
        onInputChanged?(GamepadInputMapping.input(
            dpad: .init(
                up: pad.dpad.up.isPressed, down: pad.dpad.down.isPressed,
                left: pad.dpad.left.isPressed, right: pad.dpad.right.isPressed
            ),
            leftStickX: pad.leftThumbstick.xAxis.value,
            leftStickY: pad.leftThumbstick.yAxis.value,
            buttonA: pad.buttonA.isPressed,
            buttonB: pad.buttonB.isPressed,
            buttonX: pad.buttonX.isPressed,
            buttonY: pad.buttonY.isPressed,
            menu: pad.buttonMenu.isPressed,
            options: pad.buttonOptions?.isPressed == true,
            leftShoulder: pad.leftShoulder.isPressed,
            rightShoulder: pad.rightShoulder.isPressed,
            isPlayStation: pad is GCDualShockGamepad || pad is GCDualSenseGamepad
        ))
    }
}
