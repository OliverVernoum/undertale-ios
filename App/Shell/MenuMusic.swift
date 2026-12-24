import AVFAudio
import Combine
import UIKit

/// Menu sound while no game runs: the shop song, and the game's two menu blips. The pause menu stays silent.
@MainActor
final class MenuMusic {
    static let shared = MenuMusic()
    static let enabled = "menuMusic"
    static let soundsEnabled = "menuSounds"

    /// Set by the root view: a game screen is up (also while it is still loading).
    var inGame = false { didSet { update() } }
    /// Set by the root view: false on screens that are not UNDERTALE's. Blips still sound there.
    var songAllowed = true { didSet { update() } }

    private var appActive = true
    private var interrupted = false
    private var playing: String?
    /// Of a phone call, in place of the menu's.
    private var callSong: String?
    private var silentMode = false
    private var sessionActive = false
    /// The data.win the blips were last read from, and which they are.
    private var soundsFrom: String?
    private var fade: Task<Void, Never>?
    private var cancellables: [AnyCancellable] = []

    private var volume: Float { Self.level(AppSettings.musicVolume) }

    private static func level(_ key: String) -> Float {
        let defaults = UserDefaults.standard
        return Float(defaults.double(forKey: AppSettings.masterVolume) * defaults.double(forKey: key))
    }

    /// Menus are up, the app is in front and no game runs.
    private var allowed: Bool { !inGame && appActive && !interrupted && !bs_is_running() }

    private func activateSession() {
        AudioSession.activate()
        sessionActive = true
    }

    /// One blip for one thing the user did. Never call it for a change the app makes itself.
    func blip(_ sound: BSMenuSound) {
        Idle.touched()
        guard allowed, UserDefaults.standard.bool(forKey: Self.soundsEnabled) else { return }
        GL.makeCurrent()
        if !sessionActive { activateSession() }
        bs_menu_sound(sound, Self.level(AppSettings.effectsVolume))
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

    /// The chosen one, or the game's shop. In DELTARUNE's menus only a chosen one.
    private var song: String? {
        if let callSong { return callSong }
        if songAllowed {
            let file = Cosmetic.chosen(.song).value, folder = GameLibrary.gameFolder
            let chosen = folder.appendingPathComponent(file.isEmpty ? "mus_shop.ogg" : file)
            return (FileManager.default.fileExists(atPath: chosen.path) ? chosen : folder.appendingPathComponent("mus_shop.ogg")).path
        }
        let file = Cosmetic.chosen(.darkSong).value
        return file.isEmpty ? nil : GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent().appendingPathComponent("mus/" + file).path
    }

    func call(_ call: PhoneCall) {
        guard allowed else { return }
        let dark = GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent()
        callSong = call.songs.lazy.map { ($0.contains("/") ? dark : GameLibrary.gameFolder).appendingPathComponent($0).path }.first { FileManager.default.fileExists(atPath: $0) }
        let heard = call.sounds.contains(where: load)
        update()
        if heard { blip(BS_MENU_CALL) }
    }

    /// "chapter sound" from the player's games into the third place, 0 = UNDERTALE.
    private var loaded: String?
    private func load(_ sound: String) -> Bool {
        if loaded == sound { return true }
        let parts = sound.split(separator: " ").map(String.init), dark = GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent()
        let good = bs_menu_call_load((parts[0] == "0" ? GameLibrary.dataWin : dark.appendingPathComponent("chapter\(parts[0])_windows/data.win")).path, parts[1])
        loaded = good ? sound : nil
        return good
    }

    /// One letter of somebody's voice, or a sound of a battle's start.
    func speak(_ sound: String, loud: Bool = false) {
        guard allowed, UserDefaults.standard.bool(forKey: Self.soundsEnabled), load(sound) else { return }
        GL.makeCurrent()
        if !sessionActive { activateSession() }
        bs_menu_sound(BS_MENU_CALL, Self.level(AppSettings.effectsVolume) * (loud ? 1 : 0.6))
    }

    /// Until a game starts, or the menus' music does again.
    func hush() {
        fade?.cancel()
        fade = nil
        bs_menu_music_volume(0)
    }

    func hangUp() {
        callSong = nil
        update()
    }

    /// Starts, stops or adjusts to match the current state. Safe to call at any time.
    func update() {
        guard allowed else {
            stop()
            return
        }
        GL.makeCurrent()
        let dataWin = GameLibrary.dataWin.path
        let sounds = Cosmetic.chosen(.sounds).value.split(separator: " ").map(String.init)
        let wanted = dataWin + sounds.joined()
        if soundsFrom != wanted, FileManager.default.fileExists(atPath: dataWin) {
            soundsFrom = wanted
            loaded = nil
            // silent blips if it fails
            _ = bs_menu_sounds_load(dataWin, sounds.first ?? "snd_squeak", sounds.last ?? "snd_select")
        }
        let path = song
        guard let path, UserDefaults.standard.bool(forKey: Self.enabled), FileManager.default.fileExists(atPath: path) else {
            if playing != nil { stop() }
            return
        }
        let silent = UserDefaults.standard.bool(forKey: AppSettings.playInSilentMode)
        if silent != silentMode, playing != nil { AudioSession.activate() } // the category changes
        silentMode = silent
        if playing == path {
            if fade == nil { bs_menu_music_volume(volume) }
            return
        }
        stop()
        activateSession()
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
        guard playing != nil || sessionActive else { return }
        playing = nil
        sessionActive = false
        GL.makeCurrent()
        bs_menu_audio_stop()
    }
}
