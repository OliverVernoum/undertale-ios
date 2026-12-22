import Foundation
import GameController

/// Game controllers and hardware keyboards. All handlers run on the main queue.
final class ControllerManager: NSObject {
    static let shared = ControllerManager()
    static let connectionDidChange = Notification.Name("ControllerManager.connectionDidChange")

    private var started = false
    /// While the game takes typed text, the keyboard's letter keys must not also act as game keys.
    var textEntry = false {
        didSet {
            guard textEntry, !oldValue else { return }
            for (code, key) in Self.keyboardMap where !Self.arrows.contains(key) {
                InputHub.shared.release(key, source: "kb-\(code.rawValue)")
            }
        }
    }
    private static let arrows: Set<GameKey> = [.up, .down, .left, .right]
    private var stickKeys: [ObjectIdentifier: Set<GameKey>] = [:]

    private static let keyboardMap: [GCKeyCode: GameKey] = [
        .upArrow: .up, .downArrow: .down, .leftArrow: .left, .rightArrow: .right,
        .keyZ: .confirm, .returnOrEnter: .confirm, .keypadEnter: .confirm,
        .keyX: .cancel, .leftShift: .cancel, .rightShift: .cancel,
        .keyC: .menu, .leftControl: .menu, .rightControl: .menu,
    ]

    var isConnected: Bool {
        GCController.controllers().contains { $0.extendedGamepad != nil }
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(controllerConnected(_:)),
                           name: .GCControllerDidConnect, object: nil)
        center.addObserver(self, selector: #selector(controllerDisconnected(_:)),
                           name: .GCControllerDidDisconnect, object: nil)
        center.addObserver(self, selector: #selector(keyboardConnected(_:)),
                           name: .GCKeyboardDidConnect, object: nil)
        center.addObserver(self, selector: #selector(keyboardDisconnected(_:)),
                           name: .GCKeyboardDidDisconnect, object: nil)
        GCController.controllers().forEach(configure)
        configureKeyboard()
        center.post(name: Self.connectionDidChange, object: self)
    }

    // MARK: Controllers

    private func configure(_ controller: GCController) {
        controller.handlerQueue = .main
        controller.extendedGamepad?.valueChangedHandler = { [weak self, weak controller] pad, _ in
            guard let self, let controller else { return }
            self.update(pad, of: controller)
        }
    }

    private func source(for controller: GCController) -> String {
        "pad-\(ObjectIdentifier(controller).hashValue)"
    }

    private func update(_ pad: GCExtendedGamepad, of controller: GCController) {
        let id = ObjectIdentifier(controller)
        let stick = DPadSectors.directions(dx: Double(pad.leftThumbstick.xAxis.value),
                                           dy: -Double(pad.leftThumbstick.yAxis.value),
                                           deadZone: 0.35, previous: stickKeys[id] ?? [])
        stickKeys[id] = stick

        var keys: Set<GameKey> = []
        if pad.dpad.up.isPressed { keys.insert(.up) }
        if pad.dpad.down.isPressed { keys.insert(.down) }
        if pad.dpad.left.isPressed { keys.insert(.left) }
        if pad.dpad.right.isPressed { keys.insert(.right) }
        if keys.isEmpty { keys = stick }   // D-pad wins, so the two can never give left+right
        if pad.buttonA.isPressed { keys.insert(.confirm) }
        if pad.buttonB.isPressed { keys.insert(.cancel) }
        if pad.buttonX.isPressed || pad.buttonY.isPressed || pad.buttonMenu.isPressed { keys.insert(.menu) }
        InputHub.shared.hold(keys, source: source(for: controller))
    }

    @objc private func controllerConnected(_ note: Notification) {
        guard let controller = note.object as? GCController else { return }
        configure(controller)
        NotificationCenter.default.post(name: Self.connectionDidChange, object: self)
    }

    @objc private func controllerDisconnected(_ note: Notification) {
        guard let controller = note.object as? GCController else { return }
        controller.extendedGamepad?.valueChangedHandler = nil
        stickKeys[ObjectIdentifier(controller)] = nil
        InputHub.shared.hold([], source: source(for: controller))
        NotificationCenter.default.post(name: Self.connectionDidChange, object: self)
    }

    // MARK: Keyboard

    private func configureKeyboard() {
        guard let keyboard = GCKeyboard.coalesced else { return }
        keyboard.handlerQueue = .main
        keyboard.keyboardInput?.keyChangedHandler = { [weak self] _, _, code, pressed in
            guard let key = Self.keyboardMap[code] else { return }
            // One source per physical key: Z and Enter both holding confirm are counted separately.
            let source = "kb-\(code.rawValue)"
            if pressed {
                if self?.textEntry == true, !Self.arrows.contains(key) { return }
                InputHub.shared.press(key, source: source)
            } else {
                InputHub.shared.release(key, source: source)
            }
        }
    }

    @objc private func keyboardConnected(_ note: Notification) {
        configureKeyboard()
    }

    @objc private func keyboardDisconnected(_ note: Notification) {
        for (code, key) in Self.keyboardMap {
            InputHub.shared.release(key, source: "kb-\(code.rawValue)")
        }
    }
}
