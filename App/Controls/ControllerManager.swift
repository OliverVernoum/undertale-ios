import Foundation
import GameController

/// What a controller or keyboard says to a menu.
enum MenuCommand { case up, down, left, right, confirm, cancel }

/// Game controllers and hardware keyboards. All handlers run on the main queue.
final class ControllerManager: NSObject {
    static let shared = ControllerManager()
    static let connectionDidChange = Notification.Name("ControllerManager.connectionDidChange")

    private var started = false
    private var actions: [PadAction] = []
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
    private var rightKeys: [ObjectIdentifier: Set<GameKey>] = [:]
    private var lastKeys: [ObjectIdentifier: Set<GameKey>] = [:]
    /// Held when a menu closed: the game must not see them until they are let go.
    private var swallowed: [ObjectIdentifier: Set<GameKey>] = [:]
    private var optionsDown = false
    /// Who holds fast-forward: a pad or the keyboard.
    private var fastSources: Set<String> = []
    var fastForward: Bool { !fastSources.isEmpty }

    static let pauseRequested = Notification.Name("ControllerManager.pauseRequested")
    /// While set, input drives the menus and not the game.
    var menuHandler: ((MenuCommand) -> Void)?

    private static let menuMap: [GameKey: MenuCommand] = [
        .up: .up, .down: .down, .left: .left, .right: .right, .confirm: .confirm, .cancel: .cancel,
    ]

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
        readButtons()
        center.addObserver(self, selector: #selector(readButtons), name: ControlsSettings.didChange, object: nil)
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

    @objc private func readButtons() { actions = ControlsSettings.load().buttons.compactMap(PadAction.init) }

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
        if pad.buttonMenu.isPressed { keys.insert(.menu) }
        let pressed = zip([pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY, pad.leftShoulder], actions).filter { $0.0.isPressed }.map { $0.1 }
        // The menus always take the same buttons, so nobody can lock themselves out.
        let fixed = keys.union(pad.buttonA.isPressed ? [.confirm] : []).union(pad.buttonB.isPressed ? [.cancel] : [])
        keys.formUnion(pressed.compactMap(\.key))

        let new = fixed.subtracting(lastKeys[id] ?? [])
        lastKeys[id] = fixed
        let options = pad.buttonOptions?.isPressed ?? false
        let optionsPressed = options && !optionsDown
        optionsDown = options

        setFast(pad.rightShoulder.isPressed || pad.rightTrigger.isPressed || pressed.contains(.fast), source: source(for: controller))
        if let menuHandler {
            swallowed[id] = keys
            InputHub.shared.hold([], source: source(for: controller))
            // The handler may change which menu is on top, so send one command per event.
            if let command = new.compactMap({ Self.menuMap[$0] }).first { menuHandler(command) }
            return
        }
        if optionsPressed { NotificationCenter.default.post(name: Self.pauseRequested, object: self) }
        let held = keys.intersection(swallowed[id] ?? [])
        swallowed[id] = held
        keys.subtract(held)
        keys.formUnion(redKeys(pad, id: id))
        InputHub.shared.hold(keys, source: source(for: controller))
    }

    private func setFast(_ on: Bool, source: String) {
        if on { fastSources.insert(source) } else { fastSources.remove(source) }
    }

    /// Right stick. Silent while the game takes typed text, where any key press counts.
    private func redKeys(_ pad: GCExtendedGamepad, id: ObjectIdentifier) -> Set<GameKey> {
        let stick = DPadSectors.directions(dx: Double(pad.rightThumbstick.xAxis.value),
                                           dy: -Double(pad.rightThumbstick.yAxis.value),
                                           deadZone: 0.35, previous: rightKeys[id] ?? [])
        rightKeys[id] = stick
        if textEntry { return [] }
        let map: [GameKey: GameKey] = [.up: .redUp, .left: .redLeft, .down: .redDown, .right: .redRight]
        return Set(stick.compactMap { map[$0] })
    }

    @objc private func controllerConnected(_ note: Notification) {
        guard let controller = note.object as? GCController else { return }
        configure(controller)
        NotificationCenter.default.post(name: Self.connectionDidChange, object: self)
    }

    @objc private func controllerDisconnected(_ note: Notification) {
        guard let controller = note.object as? GCController else { return }
        controller.extendedGamepad?.valueChangedHandler = nil
        let id = ObjectIdentifier(controller)
        stickKeys[id] = nil
        rightKeys[id] = nil
        lastKeys[id] = nil
        swallowed[id] = nil
        InputHub.shared.hold([], source: source(for: controller))
        setFast(false, source: source(for: controller))
        NotificationCenter.default.post(name: Self.connectionDidChange, object: self)
    }

    // MARK: Keyboard

    private func configureKeyboard() {
        guard let keyboard = GCKeyboard.coalesced else { return }
        keyboard.handlerQueue = .main
        keyboard.keyboardInput?.keyChangedHandler = { [weak self] _, _, code, pressed in
            if code == .tab { self?.setFast(pressed, source: "kb") }
            guard let key = Self.keyboardMap[code] else { return }
            // One source per physical key: Z and Enter both holding confirm are counted separately.
            let source = "kb-\(code.rawValue)"
            if pressed, let handler = self?.menuHandler {
                if let command = Self.menuMap[key] { handler(command) }
                return
            }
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
        setFast(false, source: "kb")
        for (code, key) in Self.keyboardMap {
            InputHub.shared.release(key, source: "kb-\(code.rawValue)")
        }
    }
}
