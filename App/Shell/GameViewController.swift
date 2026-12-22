import UIKit
import SwiftUI
import Combine
import OpenGLES
import OpenGLES.ES3

struct GameScreen: UIViewControllerRepresentable {
    let editOnly: Bool
    var dojo: DojoRun? = nil
    let onExit: (String?) -> Void

    func makeUIViewController(context: Context) -> GameViewController {
        GameViewController(editOnly: editOnly, dojo: dojo, onExit: onExit)
    }

    func updateUIViewController(_ controller: GameViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: GameViewController, coordinator: ()) {
        controller.shutdown()
    }
}

/// The game screen. With `editOnly` it never starts the engine and only edits the touch layout.
final class GameViewController: UIViewController {
    private let editOnly: Bool
    private let dojo: DojoRun?
    private var scratch: URL?
    private let onExit: (String?) -> Void

    private let textInput = TextEntryView(frame: .zero)
    private var textEntry = false
    private var keyboardFrame = CGRect.null // screen coordinates
    private let gameView = GameView(frame: .zero)
    private let controls = TouchControlsView(frame: .zero)
    private let pauseButton = UIButton(configuration: .gray())
    private let loadingLabel = UILabel()
    private let pauseMenu = UIView()

    private var displayLink: CADisplayLink?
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

    private static let buttonSize: CGFloat = 44

    init(editOnly: Bool, dojo: DojoRun?, onExit: @escaping (String?) -> Void) {
        self.editOnly = editOnly
        self.dojo = dojo
        self.onExit = onExit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Views

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(textInput)
        view.addSubview(gameView)
        view.addSubview(controls)

        loadingLabel.text = editOnly ? "" : "Loading…"
        loadingLabel.textColor = .white
        view.addSubview(loadingLabel)

        pauseButton.configuration?.image = UIImage(systemName: "pause.fill")
        pauseButton.accessibilityLabel = "Pause menu"
        pauseButton.addAction(UIAction { [weak self] _ in self?.showMenu() }, for: .touchUpInside)
        view.addSubview(pauseButton)

        buildPauseMenu()
        subscribe()
        if editOnly { beginEditing() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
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
        var sideInset = size + 4
        var bottomReserve: CGFloat = 0
        if !controls.isHidden {
            let isPad = traitCollection.userInterfaceIdiom == .pad
            let scale = max(1, CGFloat(ControlsSettings.load().size))
            sideInset = (isPad ? 162 : 120) * scale
            bottomReserve = (isPad ? 200 : 150) * scale + 90
        }
        // `portrait` is the window's, not that of the area left above the keyboard.
        let border = !portrait && Extras.hasBorder
        gameView.frame = Self.pictureRect(safe: safe, scale: max(1, traitCollection.displayScale),
                                          integer: UserDefaults.standard.bool(forKey: AppSettings.integerScale),
                                          portrait: portrait, sideInset: sideInset,
                                          bottomReserve: bottomReserve, border: border)
        controls.frame = view.bounds
        controls.pictureFrame = border ? Self.gameRect(inBorder: gameView.frame) : gameView.frame
        pauseMenu.frame = view.bounds
        pauseButton.frame = CGRect(x: portrait ? safe.maxX - size - 4 : safe.minX + 2,
                                   y: safe.minY + 2, width: size, height: size)
        loadingLabel.sizeToFit()
        loadingLabel.center = gameView.center
        applyExtras()
    }

    private func applyExtras() {
        guard !editOnly, !finished else { return }
        GL.makeCurrent()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        bs_set_extras(Extras.current(portrait: safe.height > safe.width))
        bs_set_mewmew_skin(Extras.currentSkin)
        bs_set_fun_value(Int32(UserDefaults.standard.integer(forKey: Extras.fun)))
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

    /// Where the game sits inside a border picture: 1280x960 centred in 1920x1080, as on PS4.
    static func gameRect(inBorder picture: CGRect) -> CGRect {
        picture.insetBy(dx: picture.width / 6, dy: picture.height / 18)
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
        let shouldRun = !finished && !editOnly && !editingLayout && !menuShown && appActive
        guard shouldRun != running else { return }
        running = shouldRun
        gameView.frozen = !shouldRun // A rotation while stopped scales the last picture instead of losing it.
        UIApplication.shared.isIdleTimerDisabled = shouldRun
        GL.makeCurrent()
        if shouldRun {
            InputHub.shared.releaseAll() // Input made while paused must not replay.
            AudioSession.activate()
            if bs_is_running() {
                AppSettings.applyVolumes()
                bs_audio_resume()
            }
            lastTimestamp = nil
            linkHz = 0
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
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
        if let lastTimestamp {
            accumulator += max(0, link.timestamp - lastTimestamp)
        } else {
            accumulator = step
        }
        lastTimestamp = link.timestamp

        var steps = 0
        var present = false
        while accumulator >= step - slack && steps < 2 {
            accumulator -= step
            steps += 1
            bs_begin_frame()
            for character in textInput.take() { bs_text(character) }
            InputHub.shared.flush()
            let result = bs_step_and_draw(gameView.pixelWidth, gameView.pixelHeight, Float(step))
            if result == BS_FRAME_EXIT {
                leave(error: nil)
                return
            }
            present = result == BS_FRAME_PRESENT
        }
        if accumulator >= step - slack { accumulator = 0 } // Too far behind: drop, never spiral.
        if present {
            gameView.present()
            loadingLabel.isHidden = true
        }
        setTextEntry(bs_wants_text())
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
        let started: Bool
        do {
            if let dojo {
                // Never the saves folder: a practice battle gets an empty one of its own.
                let folder = try DojoScratch.make()
                scratch = folder
                started = dojo.battle == DojoRun.mewMew
                    ? bs_mewmew_start(GameLibrary.dataWin.path, folder.path, gameView.framebuffer, dojo.level)
                    : bs_dojo_start(GameLibrary.dataWin.path, folder.path, gameView.framebuffer,
                                    dojo.battle, dojo.level)
            } else {
                try SaveStore.prepare()
                started = bs_start(GameLibrary.dataWin.path, SaveStore.savesFolder.path, gameView.framebuffer)
            }
        } catch {
            leave(error: "Could not create the saves folder: \(error.localizedDescription)")
            return
        }
        guard started else {
            leave(error: "The game could not be started. Try re-importing the game folder.")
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
        updateRunState()
        cancellables.removeAll()
        GL.makeCurrent()
        stopEngine()
        gameView.destroy()
        AudioSession.deactivate()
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

    private func buildPauseMenu() {
        pauseMenu.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        pauseMenu.accessibilityViewIsModal = true
        pauseMenu.isHidden = true

        var buttons = [
            menuButton("Resume") { [weak self] in self?.hideMenu() },
            menuButton("Settings") { [weak self] in self?.showSettings() },
        ]
        if dojo == nil {
            buttons.append(menuButton("Quit to home") { [weak self] in self?.confirmQuit() })
        } else {
            buttons.append(menuButton("Restart battle") { [weak self] in self?.restartBattle() })
            buttons.append(menuButton("Quit to Dojo") { [weak self] in self?.leave(error: nil) })
        }
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        pauseMenu.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: pauseMenu.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: pauseMenu.centerYAnchor),
            stack.widthAnchor.constraint(equalToConstant: 240),
        ])
        view.addSubview(pauseMenu)
    }

    private func menuButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.buttonSize = .large
        return UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    }

    private func showMenu() {
        guard !finished, !editingLayout else { return }
        menuShown = true
        pauseMenu.isHidden = false
        updateRunState()
        UIAccessibility.post(notification: .screenChanged, argument: pauseMenu)
    }

    private func hideMenu() {
        menuShown = false
        pauseMenu.isHidden = true
        view.setNeedsLayout() // Picks up a changed integer scaling setting.
        updateRunState()
    }

    private func showSettings() {
        let settings = SettingsView { [weak self] in self?.dismiss(animated: true) }
        present(UIHostingController(rootView: NavigationStack { settings }), animated: true)
    }

    private func confirmQuit() {
        let alert = UIAlertController(title: "Quit to home?",
                                      message: "Progress since your last save will be lost.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Quit", style: .destructive) { [weak self] _ in
            self?.leave(error: nil)
        })
        present(alert, animated: true)
    }

    private func beginEditing() {
        guard !finished else { return }
        editingLayout = true
        controls.isEditing = true
        pauseMenu.isHidden = true
        pauseButton.isHidden = true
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
        if menuShown { pauseMenu.isHidden = false }
        updateRunState()
    }
}
