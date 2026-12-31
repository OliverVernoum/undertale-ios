import AVFAudio
import Combine

/// `.soloAmbient` is the default: like most games it respects the silent switch and stops other apps'
/// audio. The "play in silent mode" setting switches to `.playback`.
@MainActor
enum AudioSession {
    static func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            let playInSilent = UserDefaults.standard.bool(forKey: AppSettings.playInSilentMode)
            try session.setCategory(playInSilent ? .playback : .soloAmbient, mode: .default)
            try session.setActive(true)
        } catch {
            // Fails during a phone call; the next resume tries again.
            print("Audio session: \(error)")
        }
    }

    /// `quietly`: the music of other apps does not start again.
    static func deactivate(quietly: Bool = false) {
        try? AVAudioSession.sharedInstance().setActive(false, options: quietly ? [] : .notifyOthersOnDeactivation)
    }

    /// Calls `pause` for interruptions, unplugged headphones and a media services reset. Resuming from
    /// the pause menu reactivates the session, then bs_audio_resume restarts (after a reset: rebuilds) audio.
    static func observe(pause: @escaping @MainActor () -> Void) -> [AnyCancellable] {
        let center = NotificationCenter.default
        let interruption = center.publisher(for: AVAudioSession.interruptionNotification)
            .filter {
                ($0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    == AVAudioSession.InterruptionType.began.rawValue
            }
        let unplugged = center.publisher(for: AVAudioSession.routeChangeNotification)
            .filter {
                ($0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            }
        // A reset wipes the session's setup, so restore it before anything touches audio again.
        let reset = center.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .handleEvents(receiveOutput: { _ in MainActor.assumeIsolated { AudioSession.activate() } })
        return [interruption.eraseToAnyPublisher(), unplugged.eraseToAnyPublisher(), reset.eraseToAnyPublisher()]
            .map { publisher in
                publisher.receive(on: DispatchQueue.main).sink { _ in
                    MainActor.assumeIsolated { pause() }
                }
            }
    }
}
