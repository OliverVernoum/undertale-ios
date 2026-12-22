import AVFAudio
import Combine
import UIKit

/// The shop song while menus are open and no game runs.
@MainActor
final class MenuMusic {
    static let shared = MenuMusic()
    static let enabled = "menuMusic"

    /// Set by the root view: a game screen is up (also while it is still loading).
    var inGame = false { didSet { update() } }

    private var appActive = true
    private var interrupted = false
    private var playing: String?
    private var silentMode = false
    private var fade: Task<Void, Never>?
    private var cancellables: [AnyCancellable] = []

    private var volume: Float {
        let defaults = UserDefaults.standard
        return Float(defaults.double(forKey: AppSettings.masterVolume) * defaults.double(forKey: AppSettings.musicVolume))
    }

    private init() {
        observe(UIApplication.willResignActiveNotification) { music, _ in music.appActive = false }
        observe(UIApplication.didBecomeActiveNotification) { music, _ in
            music.appActive = true
            music.interrupted = false
        }
        observe(AVAudioSession.interruptionNotification) { music, note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            music.interrupted = type == AVAudioSession.InterruptionType.began.rawValue
        }
        // The old device is dead after a reset.
        observe(AVAudioSession.mediaServicesWereResetNotification) { music, _ in music.stop() }
        observe(UserDefaults.didChangeNotification) { _, _ in }
    }

    private func observe(_ name: Notification.Name, _ change: @escaping @MainActor (MenuMusic, Notification) -> Void) {
        NotificationCenter.default.publisher(for: name)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    change(self, note)
                    self.update()
                }
            }
            .store(in: &cancellables)
    }

    /// Starts, stops or adjusts to match the current state. Safe to call at any time.
    func update() {
        let path = GameLibrary.gameFolder.appendingPathComponent("mus_shop.ogg").path
        let wanted = UserDefaults.standard.bool(forKey: Self.enabled) && !inGame && appActive && !interrupted
            && !bs_is_running() && FileManager.default.fileExists(atPath: path)
        guard wanted else {
            stop()
            return
        }
        GL.makeCurrent()
        let silent = UserDefaults.standard.bool(forKey: AppSettings.playInSilentMode)
        if silent != silentMode, playing != nil { AudioSession.activate() } // the category changes
        silentMode = silent
        if playing == path {
            if fade == nil { bs_menu_music_volume(volume) }
            return
        }
        stop()
        AudioSession.activate()
        guard bs_menu_music_start(path, 0) else { return }
        playing = path
        fade = Task { [weak self] in
            for step in 1...20 {
                try? await Task.sleep(nanoseconds: 75_000_000)
                guard let self, !Task.isCancelled else { return }
                bs_menu_music_volume(self.volume * Float(step) / 20)
            }
            self?.fade = nil
        }
    }

    func stop() {
        fade?.cancel()
        fade = nil
        guard playing != nil else { return }
        playing = nil
        GL.makeCurrent()
        bs_menu_music_stop()
    }
}
