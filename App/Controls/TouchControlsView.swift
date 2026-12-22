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

    init(control: TouchControl) {
        self.control = control
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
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
        let circle = UIBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
        let isDown = control.key.map { pressed.contains($0) } ?? false
        (isDown ? UIColor(white: 0.85, alpha: 0.8) : UIColor(white: 0.15, alpha: 0.8)).setFill()
        circle.fill()
        UIColor.white.setStroke()
        circle.lineWidth = 2
        circle.stroke()

        if control == .dpad {
            drawArrows()
        } else {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: bounds.width * 0.4, weight: .bold),
                .foregroundColor: isDown ? UIColor.black : UIColor.white,
            ]
            let text = control.title as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                      withAttributes: attributes)
        }

        if outlined {
            let box = UIBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            box.lineWidth = selected ? 4 : 2
            box.setLineDash([6, 4], count: 2, phase: 0)
            UIColor.systemYellow.setStroke()
            box.stroke()
        }
    }

    private func drawArrows() {
        let r = bounds.width / 2
        let arrows: [(GameKey, CGFloat, CGFloat)] = [(.up, 0, -1), (.down, 0, 1), (.left, -1, 0), (.right, 1, 0)]
        for (key, ux, uy) in arrows {
            let tip = CGPoint(x: bounds.midX + ux * r * 0.82, y: bounds.midY + uy * r * 0.82)
            let base = CGPoint(x: bounds.midX + ux * r * 0.45, y: bounds.midY + uy * r * 0.45)
            let path = UIBezierPath()
            path.move(to: tip)
            path.addLine(to: CGPoint(x: base.x - uy * r * 0.22, y: base.y + ux * r * 0.22))
            path.addLine(to: CGPoint(x: base.x + uy * r * 0.22, y: base.y - ux * r * 0.22))
            path.close()
            (pressed.contains(key) ? UIColor.systemYellow : UIColor.white).setFill()
            path.fill()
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

    private struct Finger {
        let onPad: Bool
        var point: CGPoint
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
        let hide = !isEditing && (!settings.touchEnabled
            || (settings.hideWithController && ControllerManager.shared.isConnected))
        if hide { releaseTouches() }
        isHidden = hide
        for view in views.values {
            view.alpha = CGFloat(isEditing ? max(settings.opacity, 0.6) : settings.opacity)
            view.outlined = isEditing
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
        layouts[layoutKey] = nil
        ControlsSettings.saveLayouts(layouts)
        setNeedsLayout()
    }

    @objc private func doneTapped() {
        isEditing = false
        NotificationCenter.default.post(name: Self.layoutDidEndEdit, object: self)
    }

    // MARK: Layout

    private var isLandscape: Bool { bounds.width > bounds.height }
    private var isPad: Bool { traitCollection.userInterfaceIdiom == .pad }
    private var layoutKey: String { "\(isLandscape ? "landscape" : "portrait")-\(isPad ? "pad" : "phone")" }
    private var safeRect: CGRect { bounds.inset(by: safeAreaInsets) }

    private func defaultLayout() -> [TouchControl: (center: CGPoint, diameter: CGFloat)] {
        let safe = safeRect
        var pad: CGFloat = isPad ? 200 : 150
        var button: CGFloat = isPad ? 90 : 68

        if isLandscape {
            // Side bars beside a centered 4:3 picture. Where they are too narrow (iPad, small
            // phones) the floors below make the controls overlap the picture's lower corners.
            let bar = (bounds.width - min(bounds.width, bounds.height * 4 / 3)) / 2
            let leftBar = bar - safeAreaInsets.left
            let rightBar = bar - safeAreaInsets.right
            pad = min(pad, max(leftBar - 6, pad * 0.75))
            button = min(button, max((rightBar - 6) / 1.7, button * 0.82))
            let z = CGPoint(x: safe.maxX - 6 - button / 2, y: safe.maxY - 6 - button * 1.5)
            return [
                .dpad: (CGPoint(x: safe.minX + 6 + pad / 2, y: safe.maxY - 16 - pad / 2), pad),
                .confirm: (z, button),
                .cancel: (CGPoint(x: z.x - button * 0.7, y: z.y + button * 0.95), button),
                .menu: (CGPoint(x: z.x, y: z.y - button * 1.3), button),
            ]
        }

        let shrink = min(1, safe.width / 360)   // Slide Over and other narrow windows
        pad *= shrink
        button *= shrink
        let y = safe.maxY - 16 - safe.height * 0.06 - pad / 2
        let right = safe.maxX - 16 - button / 2
        return [
            .dpad: (CGPoint(x: safe.minX + 16 + pad / 2, y: y), pad),
            .confirm: (CGPoint(x: right, y: y - button * 0.4), button),
            .cancel: (CGPoint(x: right - button - 6, y: y + button * 0.5), button),
            .menu: (CGPoint(x: right, y: y - button * 1.6), button),
        ]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = safeRect
        guard safe.width > 0, safe.height > 0 else { return }
        let saved = layouts[layoutKey] ?? [:]
        for (control, standard) in defaultLayout() {
            guard let view = views[control] else { continue }
            var center = standard.center
            var diameter = standard.diameter * CGFloat(settings.size)
            if let placement = saved[control.rawValue] {
                center = CGPoint(x: safe.minX + CGFloat(placement.x) * safe.width,
                                 y: safe.minY + CGFloat(placement.y) * safe.height)
                diameter *= CGFloat(placement.scale)
            }
            diameter = min(diameter, safe.width, safe.height)
            view.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            view.center = clamp(center, radius: diameter / 2, in: safe)
        }
        bringSubviewToFront(editBar)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private func clamp(_ point: CGPoint, radius: CGFloat, in rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, rect.minX + radius), rect.maxX - radius),
                y: min(max(point.y, rect.minY + radius), rect.maxY - radius))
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
            fingers[ObjectIdentifier(touch)] = Finger(onPad: hit == .dpad, point: point)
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
        for finger in fingers.values {
            if finger.onPad {
                guard let view = views[.dpad], view.bounds.width > 0 else { continue }
                let radius = view.bounds.width / 2
                keys.formUnion(DPadSectors.directions(
                    dx: Double((finger.point.x - view.center.x) / radius),
                    dy: Double((finger.point.y - view.center.y) / radius),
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
        for view in views.values { view.pressed = keys }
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
        let clamped = clamp(center, radius: view.bounds.width / 2, in: safe)
        let oldScale = layouts[layoutKey]?[control.rawValue]?.scale ?? 1
        layouts[layoutKey, default: [:]][control.rawValue] = ControlsSettings.Placement(
            x: Double((clamped.x - safe.minX) / safe.width),
            y: Double((clamped.y - safe.minY) / safe.height),
            scale: (oldScale * factor).clamped(to: ControlsSettings.scaleRange))
        setNeedsLayout()
        layoutIfNeeded()
    }
}
