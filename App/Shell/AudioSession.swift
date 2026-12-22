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

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Calls `pause` for interruptions, unplugged headphones and a media services reset. Resuming from
    /// the pause menu reactivates the session and restarts the engine's audio.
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
        let reset = center.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
        return [interruption.eraseToAnyPublisher(), unplugged.eraseToAnyPublisher(), reset.eraseToAnyPublisher()]
            .map { publisher in
                publisher.receive(on: DispatchQueue.main).sink { _ in
                    MainActor.assumeIsolated { pause() }
                }
            }
    }
}
