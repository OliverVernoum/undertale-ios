import UIKit

private enum TouchControl: String, CaseIterable {
    case dpad, confirm, cancel, menu

    var key: GameKey? {
        switch self {
        case .dpad: return nil
        case .confirm: return .confirm
        case .cancel: return .cancel
        case .menu: return .menu
        }
    }
    var title: String {
        switch self {
        case .dpad: return ""
        case .confirm: return "Z"
        case .cancel: return "X"
        case .menu: return "C"
        }
    }
    var spokenName: String {
        switch self {
        case .dpad: return "Direction pad"
        case .confirm: return "Confirm, Z"
        case .cancel: return "Cancel, X"
        case .menu: return "Menu, C"
        }
    }
}

/// Drawing and accessibility only; all touches are handled by TouchControlsView.
private final class ControlView: UIView {
    let control: TouchControl
    var pressed: Set<GameKey> = [] { didSet { if pressed != oldValue { setNeedsDisplay() } } }
    var outlined = false { didSet { setNeedsDisplay() } }
    var selected = false { didSet { setNeedsDisplay() } }
    var style = ControlsSettings.Style.dpad { didSet { if style != oldValue { setNeedsDisplay() } } }
    /// Joystick only: where the knob is and where a floating base was put, in radii from the centre.
    var knob = CGPoint.zero { didSet { if knob != oldValue { setNeedsDisplay() } } }
    var base = CGPoint.zero { didSet { if base != oldValue { setNeedsDisplay() } } }

    init(control: TouchControl) {
        self.control = control
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        clipsToBounds = false
        isAccessibilityElement = true
        accessibilityLabel = control.spokenName
        accessibilityTraits = control == .dpad ? .allowsDirectInteraction : .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func accessibilityActivate() -> Bool {
        guard let key = control.key, !outlined else { return false }
        InputHub.shared.press(key, source: "accessibility")
        InputHub.shared.release(key, source: "accessibility")   // the queue still gives one full step
        return true
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.interpolationQuality = .none // pixel art stays sharp
        if control != .dpad {
            drawButton()
        } else if style == .dpad {
            drawPad()
        } else {
            drawStick(context)
        }

        if outlined {
            let box = UIBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            box.lineWidth = selected ? 4 : 2
            box.setLineDash([6, 4], count: 2, phase: 0)
            UIColor.systemYellow.setStroke()
            box.stroke()
        }
    }

    /// Handheld look: the area whose colours to wear, else 0.
    var area = 0 { didSet { if area != oldValue { setNeedsDisplay() } } }

    private static let dim = UIColor(white: 0.05, alpha: 0.85)

    private func drawButton() {
        let isDown = control.key.map { pressed.contains($0) } ?? false
        // Inside the circle that takes the touch; the game's art is round itself.
        let square = bounds.insetBy(dx: bounds.width * 0.11, dy: bounds.height * 0.11)
        if let image = Art.image(Art.button(control.rawValue, pressed: isDown), area: area) {
            image.draw(in: Art.fromGame ? Art.sharp(image, in: bounds) : square)
            return
        }
        let colour = isDown ? Theme.yellow : Theme.orange
        let line = max(3, (bounds.width / 18).rounded())
        Self.dim.setFill()
        UIRectFill(square)
        colour.setStroke()
        let frame = UIBezierPath(rect: square.insetBy(dx: line / 2, dy: line / 2))
        frame.lineWidth = line
        frame.stroke()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.uiFont(bounds.width * 0.4), .foregroundColor: colour,
        ]
        let text = control.title as NSString
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                  withAttributes: attributes)
    }

    private func drawPad() {
        let directions: [(GameKey, String, CGFloat, CGFloat)] = [
            (.up, "up", 0, -1), (.down, "down", 0, 1), (.left, "left", -1, 0), (.right, "right", 1, 0),
        ]
        if let image = Art.image(Art.dpad, area: area) {
            let rect = Art.sharp(image, in: bounds)
            image.draw(in: rect)
            for (key, name, _, _) in directions where pressed.contains(key) {
                Art.image(Art.dpadLit(name))?.draw(in: rect)
            }
            return
        }
        // A plus of three cells by three.
        let cell = bounds.width * 0.3
        let centre = CGRect(x: bounds.midX - cell / 2, y: bounds.midY - cell / 2, width: cell, height: cell)
        let arms = directions.map { (key: $0.0, rect: centre.offsetBy(dx: $0.2 * cell, dy: $0.3 * cell)) }
        UIColor.white.setFill()
        for rect in arms.map({ $0.rect }) + [centre] { UIRectFill(rect.insetBy(dx: -3, dy: -3)) }
        Self.dim.setFill()
        UIRectFill(centre)
        for arm in arms {
            (pressed.contains(arm.key) ? Theme.yellow : Self.dim).setFill()
            UIRectFill(arm.rect)
        }
        UIColor.white.setFill()
        for arm in arms where !pressed.contains(arm.key) {
            UIRectFill(arm.rect.insetBy(dx: cell * 0.36, dy: cell * 0.36))
        }
    }

    private func drawStick(_ context: CGContext) {
        let radius = bounds.width / 2
        let centre = CGPoint(x: bounds.midX + base.x * radius, y: bounds.midY + base.y * radius)
        let ring = bounds.offsetBy(dx: base.x * radius, dy: base.y * radius)
            .insetBy(dx: bounds.width * 0.08, dy: bounds.width * 0.08)
        if let image = Art.image(Art.stickRing, area: area) {
            image.draw(in: Art.sharp(image, in: ring))
        } else {
            // An eight-sided frame, which reads as a pixel circle.
            let cut = ring.width * 0.29
            let path = UIBezierPath()
            path.move(to: CGPoint(x: ring.minX + cut, y: ring.minY))
            for point in [(ring.maxX - cut, ring.minY), (ring.maxX, ring.minY + cut), (ring.maxX, ring.maxY - cut),
                          (ring.maxX - cut, ring.maxY), (ring.minX + cut, ring.maxY), (ring.minX, ring.maxY - cut),
                          (ring.minX, ring.minY + cut)] {
                path.addLine(to: CGPoint(x: point.0, y: point.1))
            }
            path.close()
            Self.dim.setFill()
            path.fill()
            (pressed.isEmpty ? UIColor.white : Theme.yellow).setStroke()
            path.lineWidth = 4
            path.stroke()
        }
        let side = bounds.width * 0.36
        let heart = CGRect(x: centre.x + knob.x * radius - side / 2, y: centre.y + knob.y * radius - side / 2,
                           width: side, height: side)
        if let image = Art.image(Art.stickKnob(pressed: !pressed.isEmpty), area: area) {
            image.draw(in: Art.sharp(image, in: heart))
        } else {
            context.addPath(Theme.heartPath(in: heart))
            context.setFillColor(Theme.red.cgColor)
            context.fillPath()
        }
    }
}

/// Overlay to be pinned to the full screen, above the game picture.
/// Battles use the same arrows/Z/X/C as the overworld, so there is no separate battle layout:
/// the D-pad keeps tracking the thumb, even outside its circle, for continuous soul movement.
final class TouchControlsView: UIView, UIGestureRecognizerDelegate {
    nonisolated static let layoutDidRequestEdit = Notification.Name("TouchControlsView.layoutDidRequestEdit")
    /// Posted when the user taps Done, in case the shell paused the game for editing.
    nonisolated static let layoutDidEndEdit = Notification.Name("TouchControlsView.layoutDidEndEdit")

    var isEditing = false {
        didSet {
            guard isEditing != oldValue else { return }
            releaseTouches()
            pan.isEnabled = isEditing
            pinch.isEnabled = isEditing
            editBar.isHidden = !isEditing
            selected = nil
            applySettings()
        }
    }

    /// Where the game picture is, in this view's coordinates. Default controls stay off it.
    var pictureFrame = CGRect.zero {
        didSet { if pictureFrame != oldValue { setNeedsLayout() } }
    }
    /// The handheld look: laid out below the picture, solid, in an area's colours. nil = the ordinary overlay.
    var handheldArea: Int? {
        didSet {
            guard handheldArea != oldValue else { return }
            if (handheldArea == nil) != (oldValue == nil) { releaseTouches() } // the controls move
            applySettings()
        }
    }
    /// Hides the controls while the on-screen keyboard is up.
    var suppressed = false {
        didSet { if suppressed != oldValue { applySettings() } }
    }

    /// Screenshots: the Simulator may report a controller of its own.
    var ignoresController = false {
        didSet { if ignoresController != oldValue { applySettings() } }
    }

    private struct Finger {
        let onPad: Bool
        var point: CGPoint
        /// Where movement is measured from: the pad's centre, or the first touch for a floating stick.
        let origin: CGPoint
    }

    private var settings = ControlsSettings.load()
    private var layouts = ControlsSettings.loadLayouts()
    private lazy var views: [TouchControl: ControlView] =
        Dictionary(uniqueKeysWithValues: TouchControl.allCases.map { ($0, ControlView(control: $0)) })
    private var fingers: [ObjectIdentifier: Finger] = [:]
    private var held: Set<GameKey> = []
    private var selected: TouchControl? {
        didSet { for (control, view) in views { view.selected = control == selected } }
    }
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    private let editBar = UIStackView()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        for control in TouchControl.allCases {
            if let view = views[control] { addSubview(view) }
        }

        pan.maximumNumberOfTouches = 1
        for recognizer in [pan, pinch] as [UIGestureRecognizer] {
            recognizer.delegate = self
            recognizer.isEnabled = false
            addGestureRecognizer(recognizer)
        }

        editBar.axis = .horizontal
        editBar.spacing = 12
        editBar.addArrangedSubview(makeButton("Reset", action: #selector(resetTapped)))
        editBar.addArrangedSubview(makeButton("Done", action: #selector(doneTapped)))
        editBar.isHidden = true
        editBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(editBar)
        NSLayoutConstraint.activate([
            editBar.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            editBar.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
        ])

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(settingsChanged),
                           name: ControlsSettings.didChange, object: nil)
        center.addObserver(self, selector: #selector(connectionChanged),
                           name: ControllerManager.connectionDidChange, object: nil)
        center.addObserver(self, selector: #selector(editRequested),
                           name: Self.layoutDidRequestEdit, object: nil)
        applySettings()
    }

    private func makeButton(_ title: String, action: Selector) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        let button = UIButton(configuration: configuration)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    // MARK: State

    private func applySettings() {
        let hide = !isEditing && (suppressed || !settings.touchEnabled
            || (settings.hideWithController && !ignoresController && ControllerManager.shared.isConnected))
        if hide { releaseTouches() }
        isHidden = hide
        for view in views.values {
            view.alpha = handheldArea != nil ? 1 : CGFloat(isEditing ? max(settings.opacity, 0.6) : settings.opacity)
            view.area = handheldArea ?? 0
            view.outlined = isEditing
            view.style = settings.style
        }
        setNeedsLayout()
    }

    @objc private func settingsChanged() {
        settings = ControlsSettings.load()
        layouts = ControlsSettings.loadLayouts()
        applySettings()
    }

    @objc private func connectionChanged() { applySettings() }
    @objc private func editRequested() { isEditing = true }

    @objc private func resetTapped() {
        MainActor.assumeIsolated { MenuMusic.shared.blip(BS_MENU_SELECT) }
        layouts[layoutKey] = nil
        ControlsSettings.saveLayouts(layouts)
        setNeedsLayout()
    }

    @objc private func doneTapped() {
        MainActor.assumeIsolated { MenuMusic.shared.blip(BS_MENU_SELECT) }
        isEditing = false
        NotificationCenter.default.post(name: Self.layoutDidEndEdit, object: self)
    }

    // MARK: Layout

    private var isLandscape: Bool { bounds.width > bounds.height }
    private var isPad: Bool { traitCollection.userInterfaceIdiom == .pad }
    private var layoutKey: String { "\(handheldArea != nil ? "handheld" : isLandscape ? "landscape" : "portrait")-\(isPad ? "pad" : "phone")" }
    private var safeRect: CGRect { bounds.inset(by: safeAreaInsets) }

    private func defaultLayout() -> [TouchControl: TouchLayout.Spot] {
        let layout = TouchLayout.defaults(bounds: bounds.size, safe: safeRect, isPad: isPad,
                                          size: CGFloat(settings.size), picture: pictureFrame,
                                          handheld: handheldArea != nil)
        return [.dpad: layout.dpad, .confirm: layout.confirm, .cancel: layout.cancel, .menu: layout.menu]
    }

    /// Diameter before the size settings, used for controls the user has placed.
    private func baseDiameter(_ control: TouchControl) -> CGFloat {
        let narrow = isLandscape ? 1 : min(1, safeRect.width / 360)
        if control == .dpad { return (isPad ? 200 : 150) * narrow }
        return TouchLayout.button(isPad: isPad, handheld: handheldArea != nil) * narrow * (control == .menu && handheldArea != nil ? TouchLayout.small : 1)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = safeRect
        guard safe.width > 0, safe.height > 0 else { return }
        let saved = layouts[layoutKey] ?? [:]
        for (control, standard) in defaultLayout() {
            guard let view = views[control] else { continue }
            var center = standard.center
            var diameter = standard.diameter // already sized and fitted
            if let placement = saved[control.rawValue] {
                center = CGPoint(x: safe.minX + CGFloat(placement.x) * safe.width,
                                 y: safe.minY + CGFloat(placement.y) * safe.height)
                diameter = baseDiameter(control) * CGFloat(settings.size) * CGFloat(placement.scale)
            }
            diameter = min(diameter, safe.width, safe.height)
            view.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            view.center = TouchLayout.clamp(center, radius: diameter / 2, in: safe)
        }
        bringSubviewToFront(editBar)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    // MARK: Hit testing

    /// Nearest control whose (slightly enlarged) circle contains the point.
    private func control(at point: CGPoint, among candidates: [TouchControl] = TouchControl.allCases) -> TouchControl? {
        var best: (control: TouchControl, score: CGFloat)?
        for control in candidates {
            guard let view = views[control], view.bounds.width > 0 else { continue }
            let distance = hypot(point.x - view.center.x, point.y - view.center.y)
            let score = distance / (view.bounds.width / 2)
            if score <= 1.15, score < (best?.score ?? .greatestFiniteMagnitude) {
                best = (control, score)
            }
        }
        return best?.control
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if isEditing { return bounds.contains(point) }   // pinch works anywhere while editing
        return control(at: point) != nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, self.point(inside: point, with: event) else { return nil }
        if isEditing, let button = super.hitTest(point, with: event) as? UIButton { return button }
        return self
    }

    // MARK: Playing

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isEditing else { return }
        haptic.prepare()
        for touch in touches {
            let point = touch.location(in: self)
            guard let hit = control(at: point) else { continue }
            let centre = views[.dpad]?.center ?? point
            fingers[ObjectIdentifier(touch)] = Finger(
                onPad: hit == .dpad, point: point,
                origin: settings.style == .floatingJoystick ? point : centre)
        }
        refreshKeys()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            fingers[ObjectIdentifier(touch)]?.point = touch.location(in: self)
        }
        refreshKeys()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        lift(touches)
    }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches { fingers[ObjectIdentifier(touch)] = nil }
        refreshKeys()
    }

    private func releaseTouches() {
        fingers.removeAll()
        refreshKeys()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { releaseTouches() }
    }

    private func refreshKeys() {
        var keys: Set<GameKey> = []
        var knob = CGPoint.zero
        var base = CGPoint.zero
        for finger in fingers.values {
            if finger.onPad {
                guard let view = views[.dpad], view.bounds.width > 0 else { continue }
                let radius = view.bounds.width / 2
                let dx = (finger.point.x - finger.origin.x) / radius
                let dy = (finger.point.y - finger.origin.y) / radius
                let reach = max(1, hypot(dx, dy) / 0.6)
                knob = CGPoint(x: dx / reach, y: dy / reach)
                base = CGPoint(x: (finger.origin.x - view.center.x) / radius,
                               y: (finger.origin.y - view.center.y) / radius)
                keys.formUnion(DPadSectors.directions(
                    dx: Double(dx), dy: Double(dy),
                    deadZone: 0.2,
                    previous: held.intersection([.up, .down, .left, .right])))
            } else if let key = control(at: finger.point, among: [.confirm, .cancel, .menu])?.key {
                keys.insert(key)
            }
        }
        if settings.haptics, !keys.subtracting(held).isEmpty { haptic.impactOccurred() }
        held = keys
        // Re-asserted on every event, so a finger still down after releaseAll() presses again.
        InputHub.shared.hold(keys, source: "touch")
        for (control, view) in views where control != .dpad { view.pressed = keys }
        views[.dpad]?.pressed = keys.intersection([.up, .down, .left, .right]) // not lit by the buttons
        views[.dpad]?.knob = knob
        views[.dpad]?.base = base
    }

    // MARK: Editing

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began {
            let now = recognizer.location(in: self)
            let moved = recognizer.translation(in: self)
            selected = control(at: CGPoint(x: now.x - moved.x, y: now.y - moved.y))
        }
        guard let selected, let view = views[selected] else { return }
        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        store(selected, center: CGPoint(x: view.center.x + translation.x, y: view.center.y + translation.y),
              scaleBy: 1)
        if recognizer.state == .ended || recognizer.state == .cancelled {
            ControlsSettings.saveLayouts(layouts)
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        if recognizer.state == .began, let hit = control(at: recognizer.location(in: self)) {
            selected = hit   // otherwise the last dragged control is resized
        }
        guard let selected, let view = views[selected] else { return }
        store(selected, center: view.center, scaleBy: Double(recognizer.scale))
        recognizer.scale = 1
        if recognizer.state == .ended || recognizer.state == .cancelled {
            ControlsSettings.saveLayouts(layouts)
        }
    }

    private func store(_ control: TouchControl, center: CGPoint, scaleBy factor: Double) {
        let safe = safeRect
        guard safe.width > 0, safe.height > 0, let view = views[control] else { return }
        let clamped = TouchLayout.clamp(center, radius: view.bounds.width / 2, in: safe)
        // A first move keeps the size on screen, even if the default had been shrunk to fit.
        let oldScale = layouts[layoutKey]?[control.rawValue]?.scale
            ?? Double(view.bounds.width / (baseDiameter(control) * CGFloat(settings.size)))
        layouts[layoutKey, default: [:]][control.rawValue] = ControlsSettings.Placement(
            x: Double((clamped.x - safe.minX) / safe.width),
            y: Double((clamped.y - safe.minY) / safe.height),
            scale: (oldScale * factor).clamped(to: ControlsSettings.scaleRange))
        setNeedsLayout()
        layoutIfNeeded()
    }
}
