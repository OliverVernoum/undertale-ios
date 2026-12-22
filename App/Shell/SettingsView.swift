import SwiftUI

enum AppSettings {
    static let masterVolume = "masterVolume"
    static let integerScale = "integerScale"
    static let playInSilentMode = "playInSilentMode"

    static func register() {
        UserDefaults.standard.register(defaults: [masterVolume: 1.0])
    }

    static var volume: Float { Float(UserDefaults.standard.double(forKey: masterVolume)) }
}

struct SettingsView: View {
    let done: () -> Void
    @AppStorage(AppSettings.masterVolume) private var volume = 1.0
    @AppStorage(AppSettings.integerScale) private var integerScale = false
    @AppStorage(AppSettings.playInSilentMode) private var playInSilentMode = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(done: @escaping () -> Void) { self.done = done }

    var body: some View {
        Form {
            Section("Sound") {
                Slider(value: $volume, in: 0...1) {
                    Text("Master volume")
                } minimumValueLabel: {
                    Image(systemName: "speaker.fill")
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3.fill")
                }
                .accessibilityLabel("Master volume")
                Toggle("Play sound in silent mode", isOn: $playInSilentMode)
            }
            Section {
                Toggle("Integer scaling", isOn: $integerScale)
            } header: {
                Text("Picture")
            } footer: {
                Text("Sharper, evenly sized pixels, sometimes with a smaller picture.")
            }
            ControlsSettingsView()
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: done)
            }
        }
        .onChange(of: volume) {
            GL.makeCurrent()
            bs_set_master_volume(AppSettings.volume)
        }
    }
}
