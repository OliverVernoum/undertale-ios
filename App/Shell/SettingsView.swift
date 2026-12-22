import SwiftUI
import UniformTypeIdentifiers

enum AppSettings {
    static let masterVolume = "masterVolume"
    static let integerScale = "integerScale"
    static let playInSilentMode = "playInSilentMode"
    static let musicVolume = "musicVolume"
    static let effectsVolume = "effectsVolume"

    static func register() {
        UserDefaults.standard.register(defaults: [masterVolume: 1.0, musicVolume: 1.0, effectsVolume: 1.0])
    }

    /// The GL context must be current.
    static func applyVolumes() {
        let defaults = UserDefaults.standard
        bs_set_master_volume(Float(defaults.double(forKey: masterVolume)))
        bs_set_music_volume(Float(defaults.double(forKey: musicVolume)))
        bs_set_effects_volume(Float(defaults.double(forKey: effectsVolume)))
    }
}

struct SettingsView: View {
    let done: () -> Void
    @AppStorage(AppSettings.masterVolume) private var volume = 1.0
    @AppStorage(AppSettings.musicVolume) private var music = 1.0
    @AppStorage(AppSettings.effectsVolume) private var effects = 1.0
    @AppStorage(AppSettings.integerScale) private var integerScale = false
    @AppStorage(AppSettings.playInSilentMode) private var playInSilentMode = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(done: @escaping () -> Void) { self.done = done }

    var body: some View {
        Form {
            GameSourceSection()
            Section("Sound") {
                volumeSlider("Master", value: $volume)
                volumeSlider("Music", value: $music)
                volumeSlider("Effects", value: $effects)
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
            Section {
                NavigationLink("Extras") { ExtrasView() }
                NavigationLink("Mods") { ModsView() }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: done)
            }
        }
        .onChange(of: [volume, music, effects]) {
            GL.makeCurrent()
            AppSettings.applyVolumes()
        }
    }

    private func volumeSlider(_ name: String, value: Binding<Double>) -> some View {
        HStack {
            Text(name).frame(width: 70, alignment: .leading).accessibilityHidden(true)
            Slider(value: value, in: 0...1)
                .accessibilityLabel("\(name) volume")
        }
    }
}

/// Which game is in use: the one built into the app or an imported folder.
private struct GameSourceSection: View {
    @ObservedObject private var library = GameLibrary.shared
    @State private var pickingFolder = false
    @State private var confirmingRemoval = false

    var body: some View {
        Section {
            if GameLibrary.usesBundled {
                Text("Built into the app")
            } else {
                Text(library.hasImported ? "Imported folder" : "Not imported yet")
            }
            if library.isImporting {
                ProgressView("Importing…")
            }
            Button("Import a game folder") { pickingFolder = true }
                .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                    if case .success(let url) = result { library.importGame(from: url) }
                }
            if library.hasImported, GameLibrary.hasBundled {
                Button("Use the built-in game", role: .destructive) { confirmingRemoval = true }
                    .confirmationDialog("Delete the imported game and its mods? Saves are kept.",
                                        isPresented: $confirmingRemoval, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { library.useBuiltInGame() }
                    }
            }
        } header: {
            Text("Game")
        } footer: {
            Text(bs_is_running() ? "Quit the game to change this." : library.message ?? "")
        }
        .disabled(library.isImporting || bs_is_running())
    }
}
