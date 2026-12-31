import GameController
import UIKit
import SwiftUI
import Combine
import OpenGLES
import OpenGLES.ES3

struct GameScreen: UIViewControllerRepresentable {
    var game = Game.undertale
    let editOnly: Bool
    var dojo: DojoRun? = nil
    var fan: FanFight? = nil
    var preview: GameViewController.Preview? = nil
    let onExit: (String?) -> Void

    func makeUIViewController(context: Context) -> GameViewController {
        GameViewController(game: game, editOnly: editOnly, dojo: dojo, fan: fan, preview: preview, onExit: onExit)
    }

    func updateUIViewController(_ controller: GameViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: GameViewController, coordinator: ()) {
        controller.shutdown()
    }
}

/// The game screen. With `editOnly` it never starts the engine and only edits the touch layout.
final class GameViewController: UIViewController {
    /// Screenshot views: the touch controls or pause menu over a grey picture, with no engine.
    enum Preview { case controls, pause }

    private let game: Game
    private let editOnly: Bool
    private let preview: Preview?
    private let dojo: DojoRun?
    private let fan: FanFight?
    private var scratch: URL?
    /// Instead of the engine, for a fan fight that is a page.
    private var web: WebFight?
    private let onExit: (String?) -> Void

    private let textInput = TextEntryView(frame: .zero)
    private var textEntry = false
    private var keyboardFrame = CGRect.null // screen coordinates
    private let gameView = GameView(frame: .zero)
    private let controls = TouchControlsView(frame: .zero)
    private let handheld = HandheldView(frame: .zero)
    private let pauseButton = UIButton(type: .custom)
    private let fastButton = UIButton(type: .custom)
    private let loadingLabel = UILabel()
    private var pauseMenu: UIViewController?
    private let previewPicture = UIView()

    private var displayLink: CADisplayLink?
    private var playingSince: CFTimeInterval = 0
    private var playedNow = 0.0
    private var cancellables: [AnyCancellable] = []
    private var lastTimestamp: CFTimeInterval?
    private var accumulator: CFTimeInterval = 0
    private var linkHz: Int32 = 0
    private var ticksBeforeStart = 2
    private var appActive = true
    private var menuShown = false
    private var editingLayout = false
    private var finished = false
    private var running = false

    /// The dojo run that just ended by itself; nil when it was quit. For the screen that follows.
    static var dojoResult: DojoResult?
    private var dojoSteps = 0.0 // seconds of game time
    private var dojoHits = 0
    private var fastTouched = false
    /// Of the setting "Tap instead of hold".
    private var fastHeld = false, fastOn = false
    private var menuTouch: MenuTouch?
    private let toast = AwardToast()
    private var lastSoundSpeed: Int32 = 0
    private var settings = ControlsSettings.load()
    private let hurtHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private let hitHaptic = UIImpactFeedbackGenerator(style: .medium)
    private var lastHaptic: CFTimeInterval = 0

    private static let buttonSize: CGFloat = 44
    private static let lastAreaKey = "controls.lastArea"
    private static let lastLookKey = "controls.lastLookArea"
    /// A BSLookArea of DELTARUNE; before the first one the grey of UNDERTALE's New Home.
    private var lookArea = GameViewController.lastLook()
    private static func lastLook() -> Int {
        let last = UserDefaults.standard.integer(forKey: lastLookKey)
        return Art.lookAreas.contains(last) ? last : 6
    }
    private var area = min(max(UserDefaults.standard.integer(forKey: lastAreaKey), 1), 7) // kept through menus and the intro

    init(game: Game, editOnly: Bool, dojo: DojoRun?, fan: FanFight?, preview: Preview?, onExit: @escaping (String?) -> Void) {
        self.game = game
        self.editOnly = editOnly
        self.preview = preview
        self.dojo = dojo
        self.fan = fan
        self.onExit = onExit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Views

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(handheld)
        view.addSubview(textInput)
        view.addSubview(gameView)
        if let fan, fan.isPage {
            let web = WebFight(folder: fan.folder) { [weak self] what in
                if what == "started" {
                    self?.loadingLabel.isHidden = true
                    AudioSession.deactivate(quietly: true) // again: the menu music may still have been stopping
                } else { self?.leave(error: what == "ended" ? nil : "\(fan.name): \(what)") }
            }
            view.addSubview(web.view)
            self.web = web
            #if DEBUG
            web.rehearse { [weak self] in self?.showMenu() } resume: { [weak self] in self?.hideMenu() }
            #endif
        }
        previewPicture.backgroundColor = .gray
        previewPicture.isHidden = preview == nil
        view.addSubview(previewPicture)
        view.addSubview(controls)

        loadingLabel.text = editOnly || preview != nil || web != nil ? "" : "Loading…" // a page says itself how far it is
        loadingLabel.textColor = .white
        loadingLabel.font = Theme.uiFont(20)
        view.addSubview(loadingLabel)

        if Art.image(Art.button("pause", pressed: false)) != nil {
            pauseButton.setImage(Art.image(Art.button("pause", pressed: true)), for: .highlighted)
            pauseButton.imageView?.layer.magnificationFilter = .nearest
            pauseButton.contentHorizontalAlignment = .fill
            pauseButton.contentVerticalAlignment = .fill
        } else {
            pauseButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
            pauseButton.tintColor = .white
            pauseButton.backgroundColor = .black
            pauseButton.layer.borderColor = UIColor.white.cgColor
            pauseButton.layer.borderWidth = 3
        }
        pauseButton.accessibilityLabel = "Pause menu"
        pauseButton.addAction(UIAction { [weak self] _ in self?.showMenu() }, for: .touchUpInside)
        view.addSubview(pauseButton)

        fastButton.accessibilityLabel = "Fast-forward"
        fastButton.contentHorizontalAlignment = .fill
        fastButton.contentVerticalAlignment = .fill
        fastButton.imageView?.layer.magnificationFilter = .nearest
        fastButton.addAction(UIAction { [weak self] _ in self?.fastTouched = true }, for: .touchDown)
        fastButton.addAction(UIAction { [weak self] _ in self?.fastTouched = false },
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
        view.addSubview(fastButton)
        view.addSubview(toast)

        subscribe()
        #if DEBUG
        if preview != nil {
            controls.ignoresController = !UserDefaults.standard.bool(forKey: "normalRules")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in // pads connect after launch
                guard let self else { return }
                let pads = GCController.controllers().map { $0.vendorName ?? "unnamed" }.joined(separator: ", ")
                self.loadingLabel.text = "Pads: \(pads.isEmpty ? "none" : pads); buttons \(self.controls.isHidden ? "hidden" : "shown")"
                self.view.setNeedsLayout()
            }
        }
        #endif
        if editOnly { beginEditing() }
        if preview == .pause { showMenu() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        if preview != nil, UserDefaults.standard.bool(forKey: "landscape") {
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        if preview != nil, UserDefaults.standard.bool(forKey: "toast") {
            for _ in 0..<12 { toast.show(Array(AwardCenter.shared.all.prefix(1))) }
        }
        #endif
        updateRunState()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var safe = view.safeAreaLayoutGuide.layoutFrame
        let size = Self.buttonSize
        let portrait = safe.height > safe.width
        let keyboard = keyboardOverlap()
        controls.suppressed = textEntry && keyboard > 100 // not for a hardware keyboard's small bar
        if keyboard > 0 { safe.size.height = max(0, min(safe.maxY, view.bounds.maxY - keyboard) - safe.minY) }
        // Room for the default touch controls: beside the picture in landscape, below it in portrait.
        settings = ControlsSettings.load()
        let isPad = traitCollection.userInterfaceIdiom == .pad
        // `portrait` is the window's, not that of the area left above the keyboard.
        let place = Self.place(in: safe, portrait: portrait, isPad: isPad, scale: max(1, traitCollection.displayScale), controls: !controls.isHidden, settings: settings, game: game)
        let border = place.border, isHandheld = place.handheld
        gameView.frame = place.picture
        web?.view.frame = place.picture
        let look = !game.hasUndertaleFeatures ? lookArea
            : settings.portraitLook > 0 ? settings.portraitLook : area
        handheld.isHidden = !isHandheld
        handheld.frame = view.bounds
        handheld.picture = gameView.frame
        handheld.area = look
        controls.handheldArea = isHandheld ? look : nil
        controls.frame = view.bounds
        controls.pictureFrame = border ? Self.gameRect(inBorder: gameView.frame) : gameView.frame
        previewPicture.frame = gameView.frame
        pauseMenu?.view.frame = view.bounds
        if let image = Art.image(Art.button("pause", pressed: false), area: isHandheld ? look : 0) {
            pauseButton.setImage(image, for: .normal)
        }
        if isHandheld {
            pauseButton.alpha = 1
            let layout = TouchLayout.defaults(bounds: view.bounds.size, safe: safe, isPad: isPad, size: CGFloat(settings.size),
                                              picture: gameView.frame, handheld: true)
            let spot = TouchLayout.pause(menu: layout.menu, in: safe)
            let circle = CGRect(x: spot.center.x - spot.diameter / 2, y: spot.center.y - spot.diameter / 2,
                                width: spot.diameter, height: spot.diameter)
            // As large as the C button beside it is drawn.
            pauseButton.frame = Art.image(Art.button("pause", pressed: false)).map { Art.sharp($0, in: circle) } ?? circle
            let fast = TouchLayout.fast(menu: layout.menu, in: safe)
            fastButton.alpha = 1
            fastButton.frame = CGRect(x: fast.center.x - fast.diameter / 2, y: fast.center.y - fast.diameter / 2,
                                      width: fast.diameter, height: fast.diameter)
        } else {
            pauseButton.alpha = CGFloat(max(0.4, settings.opacity)) // the art is opaque
            pauseButton.frame = CGRect(x: portrait ? safe.maxX - size - 4 : safe.minX + 2,
                                       y: safe.minY + 2, width: size, height: size)
            fastButton.alpha = pauseButton.alpha
            fastButton.frame = pauseButton.frame.offsetBy(dx: portrait ? -size - 8 : 0, dy: portrait ? 0 : size + 8)
        }
        fastButton.setImage(Art.fast(area: isHandheld ? look : 0), for: .normal)
        fastButton.isHidden = !settings.fastButton || controls.isHidden || editOnly || editingLayout || web != nil
        if fastButton.isHidden { fastTouched = false }
        loadingLabel.sizeToFit()
        loadingLabel.center = gameView.center
        applyExtras()
    }

    private func applyExtras() {
        guard !editOnly, preview == nil, !finished else { return }
        GL.makeCurrent()
        bs_set_calm(UserDefaults.standard.bool(forKey: AppSettings.calm))
        bs_set_assist(AppSettings.assist(dojo: dojo != nil))
        bs_set_soul_colour(Cosmetic.soulColour(Cosmetic.chosen(.soul).value))
        guard game.hasUndertaleFeatures else {
            // The engine keeps these between games, so switch them off.
            bs_set_extras(BSExtras())
            bs_set_fun_value(0)
            return
        }
        let safe = view.safeAreaLayoutGuide.layoutFrame
        bs_set_extras(Extras.current(portrait: safe.height > safe.width))
        bs_set_mewmew_skin(Extras.currentSkin)
        bs_set_fun_value(Int32(UserDefaults.standard.integer(forKey: Extras.fun)))
    }

    // MARK: Taps on the game's picture. The controls take theirs before this sees them.

    /// A finger on a menu. Quick and still: a tap. Quick and far: a swipe. Resting: the choice under it is marked, follows it, and is taken where it lifts.
    private struct MenuTouch {
        let touch: UITouch
        let start: CGPoint
        let time = CACurrentMediaTime()
        var marked: CGPoint?
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard web == nil, settings.touchMenus, menuTouch == nil, let touch = touches.first,
              controls.pictureFrame.contains(touch.location(in: view)) else { return }
        let start = touch.location(in: view)
        // Without a menu there is nothing to aim at, and the bar of FIGHT needs the very moment.
        guard bs_menu_open() else { return tapGame(at: start) }
        menuTouch = MenuTouch(touch: touch, start: start)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            guard let self, let resting = self.menuTouch, resting.touch === touch, resting.start == start, resting.marked == nil,
                  Self.distance(touch.location(in: self.view), start) < 12 else { return }
            self.mark(at: start)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let menuTouch, touches.contains(menuTouch.touch) else { return }
        let now = menuTouch.touch.location(in: view)
        // Slow from the beginning is no swipe either.
        guard menuTouch.marked != nil || CACurrentMediaTime() - menuTouch.time > 0.3 else { return }
        if menuTouch.marked.map({ Self.distance($0, now) > 8 }) ?? true { mark(at: now) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let menuTouch, touches.contains(menuTouch.touch) else { return }
        self.menuTouch = nil
        let end = menuTouch.touch.location(in: view), dx = end.x - menuTouch.start.x, dy = end.y - menuTouch.start.y
        if menuTouch.marked != nil {
            // Slid away and beside the menu: nothing. Never moved: as good as a tap.
            tapGame(at: end, hypot(dx, dy) > 24 ? BS_TAP_DROP : BS_TAP_CHOOSE)
        } else if hypot(dx, dy) < 32 {
            tapGame(at: menuTouch.start)
        } else if abs(dx) > abs(dy) {
            bs_swipe(dx > 0 ? 39 : 37)
        } else {
            bs_swipe(dy > 0 ? 40 : 38)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let menuTouch, touches.contains(menuTouch.touch) { self.menuTouch = nil }
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func mark(at point: CGPoint) {
        menuTouch?.marked = point
        tapGame(at: point, BS_TAP_POINT)
    }

    private func tapGame(at point: CGPoint, _ kind: BSTap = BS_TAP_CHOOSE) {
        let picture = controls.pictureFrame
        guard picture.width > 0, picture.height > 0 else { return }
        bs_tap(Float((point.x - picture.minX) / picture.width), Float((point.y - picture.minY) / picture.height), kind)
    }

    /// Exact 4:3 (16:9 with a border), so the engine's own letterboxing has nothing to do. Portrait: at the
    /// top, under a strip for the pause button. Landscape: centred. The touch controls may lie over a border,
    /// so with one only its 4:3 centre has to leave `sideInset` free.
    static func pictureRect(safe: CGRect, scale: CGFloat, integer: Bool, portrait: Bool? = nil,
                            sideInset: CGFloat = 48, bottomReserve: CGFloat = 0, border: Bool = false) -> CGRect {
        let portrait = portrait ?? (safe.height > safe.width)
        let inset = min(sideInset, safe.width / 4)
        var area = safe.insetBy(dx: border ? 0 : inset, dy: 0)
        if portrait {
            let top = buttonSize + 4
            let height = safe.height - top
            area = CGRect(x: safe.minX, y: safe.minY + top, width: safe.width,
                          height: height - min(bottomReserve, height * 0.45))
        } else if border {
            let width = min(safe.width, (safe.width - 2 * inset) * 1.5)
            area = safe.insetBy(dx: (safe.width - width) / 2, dy: 0)
        }
        let ratio: (w: CGFloat, h: CGFloat) = border ? (16, 9) : (4, 3)
        var units = max(0, floor(min(area.width * scale / ratio.w, area.height * scale / ratio.h)))
        // The 640x480 game is 160 units of 4x3, or 60 units of 16x9 (its share of the border picture).
        let gameUnits: CGFloat = border ? 60 : 160
        if integer, units >= gameUnits { units = floor(units / gameUnits) * gameUnits }
        let width = units * ratio.w / scale
        let height = units * ratio.h / scale
        let x = floor((area.midX - width / 2) * scale) / scale
        let y = portrait ? area.minY : floor((area.midY - height / 2) * scale) / scale
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// The picture in the handheld look: framed, with no strip above it, as the pause button is at the bottom.
    static func handheldPicture(safe: CGRect, scale: CGFloat, integer: Bool, isPad: Bool, size: CGFloat) -> CGRect {
        let strip = buttonSize + 4 - 14 // pictureRect leaves this much more room at the top
        return pictureRect(safe: CGRect(x: safe.minX + 14, y: safe.minY - strip, width: safe.width - 28,
                                        height: safe.height + strip),
                           scale: scale, integer: integer, portrait: true,
                           bottomReserve: (isPad ? 200 : 150) * max(1, size) + 110)
    }

    /// Where the game sits inside a border picture: 1280x960 centred in 1920x1080, as on PS4.
    static func gameRect(inBorder picture: CGRect) -> CGRect {
        picture.insetBy(dx: picture.width / 6, dy: picture.height / 18)
    }

    /// The picture, whether it has a border and whether the handheld look is around it.
    static func place(in safe: CGRect, portrait: Bool, isPad: Bool, scale: CGFloat, controls: Bool, settings: ControlsSettings, game: Game) -> (picture: CGRect, border: Bool, handheld: Bool) {
        var sideInset = buttonSize + 4
        var bottomReserve: CGFloat = 0
        if controls {
            let larger = max(1, CGFloat(settings.size))
            sideInset = (isPad ? 162 : 120) * larger
            bottomReserve = (isPad ? 200 : 150) * larger + 90
        }
        let border = !portrait && game.hasUndertaleFeatures && Extras.hasBorder
        let handheld = portrait && controls && settings.portraitLook >= 0
        let integer = UserDefaults.standard.bool(forKey: AppSettings.integerScale)
        let picture = handheld
            ? handheldPicture(safe: safe, scale: scale, integer: integer, isPad: isPad, size: CGFloat(settings.size))
            : pictureRect(safe: safe, scale: scale, integer: integer, portrait: portrait,
                          sideInset: sideInset, bottomReserve: bottomReserve, border: border)
        return (picture, border, handheld)
    }

    /// Where DELTARUNE's heart is on its first screen, beside "Yes", before the game runs: 18 of 640x480 pixels wide.
    static func firstHeart() -> CGRect? {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return nil }
        let safe = window.bounds.inset(by: window.safeAreaInsets), settings = ControlsSettings.load()
        let picture = place(in: safe, portrait: safe.height > safe.width, isPad: window.traitCollection.userInterfaceIdiom == .pad,
                            scale: max(1, window.traitCollection.displayScale), controls: !(settings.hideWithController && ControllerManager.shared.isConnected),
                            settings: settings, game: .deltarune).picture
        let unit = picture.width / 640
        return CGRect(x: picture.minX + 269 * unit, y: picture.minY + 268 * unit, width: 18 * unit, height: 18 * unit)
    }

    static func pictureRectSelfCheck() -> Bool {
        let phone = pictureRect(safe: CGRect(x: 0, y: 0, width: 390, height: 750), scale: 3, integer: false)
        let pad = pictureRect(safe: CGRect(x: 0, y: 0, width: 1180, height: 820), scale: 2, integer: true)
        let bordered = pictureRect(safe: CGRect(x: 0, y: 0, width: 1180, height: 820), scale: 2, integer: true,
                                   border: true)
        return abs(phone.width * 3 - phone.height * 4) < 0.01 && phone.height == 292 && phone.minY == 48
            && pad.width == 960 && pad.height == 720 && pad.minX == 110
            && bordered.width == 960 && bordered.height == 540
    }

    // MARK: Text entry

    /// Height of a docked keyboard over this view. A floating one does not move the picture.
    private func keyboardOverlap() -> CGFloat {
        guard textEntry, !keyboardFrame.isNull, let screen = view.window?.screen else { return 0 }
        let frame = view.convert(keyboardFrame, from: screen.coordinateSpace)
        guard frame.maxY >= view.bounds.maxY - 1 else { return 0 }
        return max(0, view.bounds.maxY - frame.minY)
    }

    private func setTextEntry(_ wanted: Bool) {
        // Again if the keyboard was dismissed by hand while the game still waits.
        if wanted, !textInput.isFirstResponder { textInput.becomeFirstResponder() }
        guard wanted != textEntry else { return }
        textEntry = wanted
        ControllerManager.shared.textEntry = wanted
        if !wanted {
            textInput.resignFirstResponder()
            _ = textInput.take()
        }
        view.setNeedsLayout()
    }

    // MARK: Run state

    private func subscribe() {
        let center = NotificationCenter.default
        // Lifecycle notifications arrive on the main thread and are handled synchronously, so GL work
        // has finished before the app is in the background.
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            center.publisher(for: name).sink { [weak self] _ in self?.setAppActive(false) }
                .store(in: &cancellables)
        }
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.setAppActive(true) }
            .store(in: &cancellables)
        center.publisher(for: TouchControlsView.layoutDidRequestEdit)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.presentedViewController != nil {
                    self.dismiss(animated: true) { self.beginEditing() }
                } else {
                    self.beginEditing()
                }
            }
            .store(in: &cancellables)
        // The controls view hides or shows itself on the same notification, so lay out after it.
        center.publisher(for: ControllerManager.connectionDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.view.setNeedsLayout() }
            .store(in: &cancellables)
        // The controls view draws the Done button and leaves edit mode itself.
        center.publisher(for: TouchControlsView.layoutDidEndEdit)
            .sink { [weak self] _ in self?.finishEditing() }
            .store(in: &cancellables)
        center.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
            .sink { [weak self] note in
                guard let self, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                else { return }
                self.keyboardFrame = frame
                self.view.setNeedsLayout()
            }
            .store(in: &cancellables)
        // Makes changes in Settings apply at once, also from the pause menu.
        center.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.view.setNeedsLayout() }
            .store(in: &cancellables)
        center.publisher(for: ControllerManager.pauseRequested)
            .sink { [weak self] _ in
                if self?.running == true { self?.showMenu() }
            }
            .store(in: &cancellables)
        cancellables += AudioSession.observe { [weak self] in
            if self?.editOnly == false { self?.showMenu() }
        }
    }

    private func setAppActive(_ active: Bool) {
        appActive = active
        if active {
            view.setNeedsLayout()
            gameView.setNeedsLayout()
        }
        updateRunState()
    }

    /// The single place that starts and stops the loop, audio and input.
    private func updateRunState() {
        let shouldRun = !finished && !editOnly && preview == nil && !editingLayout && !menuShown && appActive
        guard shouldRun != running else { return }
        running = shouldRun
        gameView.frozen = !shouldRun // A rotation while stopped scales the last picture instead of losing it.
        UIApplication.shared.isIdleTimerDisabled = shouldRun
        GL.makeCurrent()
        web?.sleep(!shouldRun)
        if shouldRun {
            MenuFocus.clearAll()
            InputHub.shared.releaseAll() // Input made while paused must not replay.
            // The two sessions would interrupt each other: the page falls silent, or this app pauses it
            if web == nil { AudioSession.activate() } else { AudioSession.deactivate(quietly: true) }
            if bs_is_running() {
                AppSettings.applyVolumes()
                bs_audio_resume()
            }
            lastTimestamp = nil
            linkHz = 0
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
            playingSince = CACurrentMediaTime()
            fastHeld = ControllerManager.shared.fastForward // the button that closed the menu
        } else {
            playedNow += CACurrentMediaTime() - playingSince
            Life.sitting = Int(playedNow) / 60
            if fan == nil { Stats.played(CACurrentMediaTime() - playingSince, game: game.rawValue, today: Surprises.dayNumber()) }
            displayLink?.invalidate()
            displayLink = nil
            fastTouched = false
            fastOn = false
            setTextEntry(false)
            InputHub.shared.releaseAll()
            if bs_is_running() {
                bs_release_all_keys()
                bs_audio_suspend()
            }
            glFinish()
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard running else { return }
        if let web {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30) // the fight's own, so that it sees every tap
            InputHub.shared.flush(to: web.key)
            return
        }
        GL.makeCurrent()
        if !bs_is_running() {
            startEngine()
            return
        }

        let hz = max(1, bs_target_hz())
        if hz != linkHz {
            linkHz = hz
            let rate = Float(min(hz, 60))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: 60, preferred: rate)
        }
        let step = 1.0 / Double(hz)
        let slack = 0.002 // Absorbs display link jitter so 30 Hz steps do not alternate 1 and 3 refreshes.
        let held = fastTouched || ControllerManager.shared.fastForward
        if held, !fastHeld { fastOn.toggle() }
        fastHeld = held
        let fast = settings.fastTap ? fastOn : held
        let speed = (fast ? Double(settings.fastSpeed) : 1) * (dojo?.slow == true ? 0.5 : 1) * (dojo?.rules.fast == true ? DojoRules.speed : 1)
        let soundSpeed = fast && settings.fastMusic ? max(1, Int32(speed)) : 1
        if soundSpeed != lastSoundSpeed {
            lastSoundSpeed = soundSpeed
            bs_set_sound_speed(soundSpeed)
        }
        let mostSteps = fast ? 2 * settings.fastSpeed : 2
        if let lastTimestamp {
            accumulator += max(0, link.timestamp - lastTimestamp) * speed
        } else {
            accumulator = step
        }
        lastTimestamp = link.timestamp

        var steps = 0
        var present = false
        while accumulator >= step - slack && steps < mostSteps {
            accumulator -= step
            steps += 1
            bs_begin_frame()
            for character in textInput.take() { bs_text(character) }
            InputHub.shared.flush()
            let result = bs_step_and_draw(gameView.pixelWidth, gameView.pixelHeight, Float(step))
            feel(bs_take_events())
            takeAwards()
            let tooMany = (dojo?.rules.hits ?? 0) > 0 && dojoHits >= dojo?.rules.hits ?? 0
            if result == BS_FRAME_EXIT || tooMany {
                keepDojoResult()
                leave(error: Self.engineError) // nil after an ordinary exit
                return
            }
            present = result == BS_FRAME_PRESENT
            if dojo != nil, !bs_dojo_waiting() { dojoSteps += step }
            takeSplit()
            // The rest can wait: a slow device must still show pictures while it hurries.
            if steps > 1, CACurrentMediaTime() - link.timestamp > 0.03 { accumulator = min(accumulator, step); break }
        }
        if accumulator >= step - slack { accumulator = 0 } // Too far behind: drop, never spiral.
        if present {
            gameView.present()
            loadingLabel.isHidden = true
        }
        setTextEntry(game.hasUndertaleFeatures && bs_wants_text())
        let now = game.hasUndertaleFeatures ? Int(bs_area()) : 0
        if now != 0, now != area {
            area = now
            UserDefaults.standard.set(now, forKey: Self.lastAreaKey) // also lays out again
        }
        let nowLook = Int(bs_look_area())
        if nowLook != 0, nowLook != lookArea || !madeWall {
            madeWall = true
            lookArea = nowLook
            Art.makeWall(area: lookArea)
            UserDefaults.standard.set(lookArea, forKey: Self.lastLookKey)
            view.setNeedsLayout()
        }
    }

    /// The wall of the area was looked for in this session.
    private var madeWall = false

    private func feel(_ events: UInt32) {
        if events & UInt32(BS_EVENT_HURT) != 0 { dojoHits += 1 }
        guard events != 0, settings.hitHaptics, CACurrentMediaTime() - lastHaptic > 0.12 else { return }
        lastHaptic = CACurrentMediaTime()
        if events & UInt32(BS_EVENT_HURT) != 0 {
            hurtHaptic.impactOccurred()
        } else {
            hitHaptic.impactOccurred()
        }
    }

    private func takeAwards() {
        var ids: [String] = []
        while let id = bs_take_award() { ids.append(String(cString: id)) }
        guard !ids.isEmpty else { return }
        let new = AwardCenter.shared.unlock(ids: ids)
        if UserDefaults.standard.object(forKey: AwardCenter.popUps) as? Bool ?? true, !new.isEmpty {
            bs_award_sound()
            toast.show(new)
        }
    }

    private var splits: [Double] = []
    private var dojoWon: Int { Int(game == .deltarune ? bs_dr_dojo_won() : bs_dojo_won()) }

    /// The time at the end of each fight of a rush, beside that of the best run.
    private func takeSplit() {
        guard let dojo, dojo.battles.count > 1, dojoWon > splits.count else { return }
        splits.append(dojoSteps)
        guard splits.count < dojo.battles.count, UserDefaults.standard.object(forKey: DojoRecords.showSplits) as? Bool ?? true else { return }
        let best = dojo.isPractice || dojo.shuffled ? nil : dojo.title.flatMap { DojoRecords.all()[$0]?.splits }
        toast.show(heading: "\(splits.count)" + (dojo.endless == nil ? " of \(dojo.battles.count) won" : " won"), title: DojoRecords.split(splits, best: best))
    }

    private func keepDojoResult() {
        guard let dojo else { return }
        let won = dojoWon
        if won > splits.count { splits.append(dojoSteps) }
        Self.dojoResult = DojoResult(won: Int(won), of: dojo.battles.count, seconds: dojoSteps, hits: dojoHits, splits: dojo.shuffled ? [] : splits)
        if let day = dojo.challenge, Self.dojoResult?.complete == true { ChallengeLog.win(day, game: game) }
    }

    private static var engineError: String? {
        let text = String(cString: bs_last_error())
        return text.isEmpty ? nil : text
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        guard running, bs_is_running() else { return } // no GL work in the background
        GL.makeCurrent()
        bs_memory_warning()
    }

    private func startEngine() {
        // Wait for a sized framebuffer and give "Loading…" a chance to appear.
        guard gameView.pixelWidth > 0 else { return }
        if ticksBeforeStart > 0 {
            ticksBeforeStart -= 1
            return
        }
        applyExtras()
        AppSettings.applyVolumes()
        Self.dojoResult = nil
        dojoSteps = 0
        dojoHits = 0
        splits = []
        bs_set_dojo_rules(dojo?.rules.noItems == true ? UInt32(BS_RULE_NO_ITEMS) : 0)
        bs_set_practice(Int32(dojo?.practice.rawValue ?? 0))
        bs_set_awards(dojo == nil && fan == nil ? AwardCenter.shared.watched(in: game) : "")
        // DELTARUNE is many times larger. Undertale's extras draw into its pages, so they stay loaded.
        let large = game == .deltarune
        bs_set_mapped_loading(large)
        bs_set_texture_budget(large ? ProcessInfo.processInfo.physicalMemory / 8 : 0)
        let started: Bool
        do {
            if let dojo {
                // Never the saves folder: a practice battle gets an empty one of its own.
                let folder = try DojoScratch.make()
                scratch = folder
                started = game == .deltarune
                    ? bs_dr_dojo_start(GameLibrary.dataWin(for: game).path, folder.path, gameView.framebuffer,
                                       dojo.battles, Int32(dojo.battles.count), dojo.heal)
                    : dojo.battles == [DojoRun.mewMew]
                    ? bs_mewmew_start(GameLibrary.dataWin.path, folder.path, gameView.framebuffer, dojo.level)
                    : bs_dojo_start(GameLibrary.dataWin.path, folder.path, gameView.framebuffer,
                                    dojo.battles, Int32(dojo.battles.count), dojo.level, dojo.heal)
            } else if let fan {
                try FileManager.default.createDirectory(at: fan.savesFolder, withIntermediateDirectories: true)
                started = bs_start(fan.dataWin.path, fan.savesFolder.path, gameView.framebuffer)
            } else {
                try SaveStore.prepare(game)
                started = bs_start(GameLibrary.dataWin(for: game).path, game.savesFolder.path, gameView.framebuffer)
            }
        } catch {
            leave(error: "Could not create the saves folder: \(error.localizedDescription)")
            return
        }
        guard started else {
            leave(error: Self.engineError ?? "The game could not be started. Try re-importing the game folder.")
            return
        }
        // Again: the master volume only reaches an audio device that exists.
        AppSettings.applyVolumes()
        // Again, in case starting the engine's audio device changed the category.
        AudioSession.activate()
        lastTimestamp = nil
    }

    /// Idempotent. Stops the engine and frees the framebuffer.
    func shutdown() {
        guard !finished else { return }
        finished = true
        removePauseMenu()
        updateRunState()
        cancellables.removeAll()
        web?.stop()
        GL.makeCurrent()
        stopEngine()
        gameView.destroy()
        // Layout editing and previews never used it, and the menu music may be playing.
        if !editOnly, preview == nil { AudioSession.deactivate() }
    }

    private func stopEngine() {
        if bs_is_running() { bs_stop() }
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
    }

    private func restartBattle() {
        GL.makeCurrent()
        stopEngine()
        ticksBeforeStart = 1
        loadingLabel.isHidden = false
        hideMenu()
    }

    private func leave(error: String?) {
        shutdown()
        onExit(error)
    }

    // MARK: Pause menu and layout editing

    private func showMenu() {
        guard !finished, !editingLayout else { return }
        menuShown = true
        addPauseMenu()
        updateRunState()
    }

    private func addPauseMenu() {
        guard pauseMenu == nil else { return }
        let menu = PauseMenu(isDojo: dojo != nil, hasExtras: game.hasUndertaleFeatures, minutes: Int(playedNow + (running ? CACurrentMediaTime() - playingSince : 0)) / 60,
                             resume: { [weak self] in self?.hideMenu() },
                             extras: { [weak self] in self?.showSettings(.extras) },
                             settings: { [weak self] in self?.showSettings(.main) },
                             photo: { [weak self] in self?.takePhoto() },
                             restart: { [weak self] in self?.restartBattle() },
                             quit: { [weak self] in self?.leave(error: nil) })
        let host = UIHostingController(rootView: menu)
        host.view.backgroundColor = .clear
        host.view.accessibilityViewIsModal = true
        addChild(host)
        host.view.frame = view.bounds
        view.addSubview(host.view)
        host.didMove(toParent: self)
        pauseMenu = host
        UIAccessibility.post(notification: .screenChanged, argument: host.view)
    }

    private func removePauseMenu() {
        pauseMenu?.willMove(toParent: nil)
        pauseMenu?.view.removeFromSuperview()
        pauseMenu?.removeFromParent()
        pauseMenu = nil
    }

    private func hideMenu() {
        menuShown = false
        removePauseMenu()
        view.setNeedsLayout() // Picks up a changed integer scaling setting.
        updateRunState()
    }

    private func showSettings(_ page: SettingsView.Page) {
        let settings = SettingsView(page: page, game: game) { [weak self] in self?.dismiss(animated: true) }
        present(UIHostingController(rootView: settings), animated: true)
    }

    /// The game goes on for a moment, without sound, for a fresh picture: the last one is gone once it was shown.
    private func takePhoto() {
        if let web {
            web.view.takeSnapshot(with: nil) { [weak self] picture, _ in if let picture { self?.show(photo: picture) } }
            return
        }
        guard bs_is_running(), gameView.pixelWidth > 0 else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("game.png")
        GL.makeCurrent()
        bs_take_photo(file.path)
        for _ in 0..<30 where bs_photo_done() == 0 {
            bs_begin_frame()
            if bs_step_and_draw(gameView.pixelWidth, gameView.pixelHeight, 1 / 30) == BS_FRAME_PRESENT { gameView.present() }
        }
        guard bs_photo_done() == 1, let data = try? Data(contentsOf: file), let picture = UIImage(data: data) else { return }
        show(photo: picture)
    }

    private func show(photo picture: UIImage) {
        let look = !game.hasUndertaleFeatures ? lookArea : area
        present(UIHostingController(rootView: PhotoView(picture: picture, line: HandheldView.line(look)) { [weak self] in self?.dismiss(animated: true) }), animated: true)
    }

    private func beginEditing() {
        guard !finished else { return }
        editingLayout = true
        controls.isEditing = true
        removePauseMenu() // It must not take controller input while hidden.
        pauseButton.isHidden = true
        fastButton.isHidden = true
        loadingLabel.isHidden = true
        updateRunState()
    }

    private func finishEditing() {
        guard editingLayout, !finished else { return }
        editingLayout = false
        if editOnly {
            leave(error: nil)
            return
        }
        pauseButton.isHidden = false
        // Editing was entered from the pause menu's settings, so return there.
        if menuShown { addPauseMenu() }
        updateRunState()
    }
}
