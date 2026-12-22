import UIKit
import SwiftUI
import Combine
import OpenGLES
import OpenGLES.ES3

struct GameScreen: UIViewControllerRepresentable {
    let editOnly: Bool
    let onExit: (String?) -> Void

    func makeUIViewController(context: Context) -> GameViewController {
        GameViewController(editOnly: editOnly, onExit: onExit)
    }

    func updateUIViewController(_ controller: GameViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: GameViewController, coordinator: ()) {
        controller.shutdown()
    }
}

/// The game screen. With `editOnly` it never starts the engine and only edits the touch layout.
final class GameViewController: UIViewController {
    private let editOnly: Bool
    private let onExit: (String?) -> Void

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

    init(editOnly: Bool, onExit: @escaping (String?) -> Void) {
        self.editOnly = editOnly
        self.onExit = onExit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Views

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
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
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let size = Self.buttonSize
        // Leaves room beside the picture for the default touch controls: FIGHT and MERCY sit in its lower corners.
        let sideInset: CGFloat = controls.isHidden ? size + 4
            : (traitCollection.userInterfaceIdiom == .pad ? 162 : 120)
        gameView.frame = Self.pictureRect(safe: safe, scale: max(1, traitCollection.displayScale),
                                          integer: UserDefaults.standard.bool(forKey: AppSettings.integerScale),
                                          sideInset: sideInset)
        controls.frame = view.bounds
        pauseMenu.frame = view.bounds
        let portrait = safe.height > safe.width
        pauseButton.frame = CGRect(x: portrait ? safe.maxX - size - 4 : safe.minX + 2,
                                   y: safe.minY + 2, width: size, height: size)
        loadingLabel.sizeToFit()
        loadingLabel.center = gameView.center
    }

    /// Exact 4:3, so the engine's own letterboxing has nothing to do. Portrait: at the top, under a strip
    /// for the pause button. Landscape: centred between the side insets.
    static func pictureRect(safe: CGRect, scale: CGFloat, integer: Bool, sideInset: CGFloat = 48) -> CGRect {
        let portrait = safe.height > safe.width
        let area = portrait
            ? CGRect(x: safe.minX, y: safe.minY + buttonSize + 4, width: safe.width, height: safe.height - buttonSize - 4)
            : safe.insetBy(dx: min(sideInset, safe.width / 4), dy: 0)
        var units = max(0, floor(min(area.width * scale / 4, area.height * scale / 3)))
        // 640x480 is 160 units of 4x3.
        if integer, units >= 160 { units = floor(units / 160) * 160 }
        let width = units * 4 / scale
        let height = units * 3 / scale
        let x = floor((area.midX - width / 2) * scale) / scale
        let y = portrait ? area.minY : floor((area.midY - height / 2) * scale) / scale
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func pictureRectSelfCheck() -> Bool {
        let phone = pictureRect(safe: CGRect(x: 0, y: 0, width: 390, height: 750), scale: 3, integer: false)
        let pad = pictureRect(safe: CGRect(x: 0, y: 0, width: 1180, height: 820), scale: 2, integer: true)
        return abs(phone.width * 3 - phone.height * 4) < 0.01 && phone.height == 292 && phone.minY == 48
            && pad.width == 960 && pad.height == 720 && pad.minX == 110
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
        UIApplication.shared.isIdleTimerDisabled = shouldRun
        GL.makeCurrent()
        if shouldRun {
            InputHub.shared.releaseAll() // Input made while paused must not replay.
            AudioSession.activate()
            if bs_is_running() {
                bs_set_master_volume(AppSettings.volume)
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
    }

    private func startEngine() {
        // Wait for a sized framebuffer and give "Loading…" a chance to appear.
        guard gameView.pixelWidth > 0 else { return }
        if ticksBeforeStart > 0 {
            ticksBeforeStart -= 1
            return
        }
        do {
            try SaveStore.prepare()
        } catch {
            leave(error: "Could not create the saves folder: \(error.localizedDescription)")
            return
        }
        guard bs_start(GameLibrary.dataWin.path, SaveStore.savesFolder.path, gameView.framebuffer) else {
            leave(error: "The game could not be started. Try re-importing the game folder.")
            return
        }
        bs_set_master_volume(AppSettings.volume)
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
        if bs_is_running() { bs_stop() }
        gameView.destroy()
        AudioSession.deactivate()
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

        let stack = UIStackView(arrangedSubviews: [
            menuButton("Resume") { [weak self] in self?.hideMenu() },
            menuButton("Settings") { [weak self] in self?.showSettings() },
            menuButton("Quit to home") { [weak self] in self?.confirmQuit() },
        ])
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
