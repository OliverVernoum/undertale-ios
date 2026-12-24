import SwiftUI
import UniformTypeIdentifiers

enum AppSettings {
    static let masterVolume = "masterVolume"
    static let integerScale = "integerScale"
    static let calm = "calm"
    static let assistDamage = "assist.damage" // percent
    static let assistMercy = "assist.mercy"
    static let assistRun = "assist.run"       // 0 off, 1 while X is held, 2 always
    static let assistRetry = "assist.retry"
    static let assistSkip = "assist.skip"
    static let playInSilentMode = "playInSilentMode"
    static let musicVolume = "musicVolume"
    static let effectsVolume = "effectsVolume"

    static func register() {
        UserDefaults.standard.register(defaults: [assistDamage: 100, masterVolume: 1.0, musicVolume: 1.0, effectsVolume: 1.0,
                                                  MenuMusic.enabled: true, MenuMusic.soundsEnabled: true])
    }

    /// Practice battles have settings of their own, and records only count without help.
    static func assist(dojo: Bool) -> BSAssist {
        let defaults = UserDefaults.standard
        guard !dojo else { return BSAssist(damage: 100, longMercy: false, run: 0, quickRetry: false, skipText: false) }
        return BSAssist(damage: Int32(defaults.integer(forKey: assistDamage)), longMercy: defaults.bool(forKey: assistMercy),
                        run: Int32(defaults.integer(forKey: assistRun)), quickRetry: defaults.bool(forKey: assistRetry),
                        skipText: defaults.bool(forKey: assistSkip))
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
    enum Page: Equatable { case main, extras, mods, controls, about }

    let done: () -> Void
    private let game: Game
    /// Where it was opened; going back from there closes the whole screen.
    private let first: Page
    @State private var page: Page
    @AppStorage(AppSettings.masterVolume) private var volume = 1.0
    @AppStorage(AppSettings.musicVolume) private var music = 1.0
    @AppStorage(AppSettings.effectsVolume) private var effects = 1.0
    @AppStorage(AppSettings.integerScale) private var integerScale = false
    @AppStorage(AppSettings.calm) private var calm = false
    @AppStorage(AppSettings.assistDamage) private var damage = 100
    @AppStorage(AppSettings.assistMercy) private var mercy = false
    @AppStorage(AppSettings.assistRun) private var run = 0
    @AppStorage(AppSettings.assistRetry) private var retry = false
    @AppStorage(AppSettings.assistSkip) private var skip = false
    @AppStorage(AppSettings.playInSilentMode) private var playInSilentMode = false
    @AppStorage(MenuMusic.enabled) private var menuMusic = true
    @AppStorage(MenuMusic.soundsEnabled) private var menuSounds = true
    @ObservedObject private var library = GameLibrary.shared
    @State private var pickingFolder = false
    @State private var confirmingRemoval = false
    @State private var controls = ControlsSettings.load()

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(page: Page = .main, game: Game = .undertale, done: @escaping () -> Void) {
        self.game = game
        self.done = done
        first = page
        _page = State(initialValue: page)
    }

    private func back() {
        if page == first { done() } else { page = .main }
    }

    var body: some View {
        switch page {
        case .main: main
        case .extras: ExtrasView(back: back)
        case .mods: ModsView(back: back)
        case .controls: ControlsSettingsView(back: back)
        case .about: AboutView(back: back)
        }
    }

    private var main: some View {
        PixelScreen(title: "SETTINGS", backTitle: "Done", back: done, scene: .snow) {
            PixelBox {
                if game.hasUndertaleFeatures {
                    PixelButton(title: "Mods and extras", icon: "icon_extras") { page = .extras }
                }
                PixelButton(title: "Controls") { page = .controls }
                PixelToggle(title: "Joystick", note: "Instead of the D-pad.", isOn: Binding(
                    get: { controls.style != .dpad },
                    set: { controls.style = $0 ? .joystick : .dpad; controls.save() }))
                if game.hasUndertaleFeatures {
                    PixelButton(title: "Mod files", icon: "icon_mods") { page = .mods }
                }
            }
            PixelBox(header: "Sound") {
                PixelSlider(title: "Master", value: $volume)
                PixelSlider(title: "Music", value: $music)
                PixelSlider(title: "Effects", value: $effects)
                PixelToggle(title: "Menu music", isOn: $menuMusic)
                PixelToggle(title: "Menu sounds", isOn: $menuSounds)
                PixelToggle(title: "Sound in silent mode", isOn: $playInSilentMode)
            }
            PixelBox(header: "Picture", footer: "Reduce flashing lowers sudden changes of brightness. It cannot promise to catch every one.") {
                PixelToggle(title: "Integer scaling", note: "Sharper, evenly sized pixels, sometimes with a smaller picture.", isOn: $integerScale)
                PixelToggle(title: "Reduce flashing", note: "Softer flashes and less screen shake.", isOn: $calm)
            }
            assistBox
            if game == .undertale { gameBox }
            UpdateBox()
            PackBox()
            PixelButton(title: "About and licences") { page = .about }
        }
        .updateDialogs()
        .onAppear { controls = ControlsSettings.load() } // the Controls page may have changed it
        .pixelDialog(isPresented: $confirmingRemoval, message: "Delete the imported game and its mods? Saves are kept.",
                     choices: [DialogChoice("Delete") { library.useBuiltInGame() }, DialogChoice("Cancel")])
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.importGame(from: url) }
        }
        .onChange(of: [volume, music, effects]) {
            GL.makeCurrent()
            AppSettings.applyVolumes()
        }
    }

    private var assistBox: some View {
        PixelBox(header: "Assist", footer: "For both games. The battle dojo ignores these and has its own.") {
            PixelPicker(title: "Damage taken", selection: $damage,
                        options: [(value: 100, name: "Normal"), (value: 75, name: "75%"), (value: 50, name: "Half"),
                                  (value: 25, name: "25%"), (value: 0, name: "None")])
            PixelToggle(title: "Longer mercy", note: "Twice as long safe after a hit.", isOn: $mercy)
            PixelToggle(title: "Hold X to skip text", note: "Stops at the next choice.", isOn: $skip)
            PixelToggle(title: "Short game over", note: "Hurries back to your last save.", isOn: $retry)
            if game.hasUndertaleFeatures {
                PixelPicker(title: "Run outside of battles", selection: $run,
                            options: [(value: 0, name: "Off"), (value: 1, name: "Hold X"), (value: 2, name: "Always")])
            }
        }
    }

    private var gameBox: some View {
        PixelBox(header: "Game",
                 footer: bs_is_running() ? "Quit the game to change this." : library.message) {
            Text(GameLibrary.usesBundled ? "Built into the app"
                 : (library.hasImported ? "Imported folder" : "Not imported yet"))
                .font(Theme.font(.body))
            if library.isImporting {
                Text("Importing…").font(Theme.font(.body))
            }
            PixelButton(title: "Import a game folder") { pickingFolder = true }
            if library.hasImported, GameLibrary.hasBundled {
                PixelButton(title: "Use the built-in game") { confirmingRemoval = true }
            }
        }
        .disabled(library.isImporting || bs_is_running())
    }
}
