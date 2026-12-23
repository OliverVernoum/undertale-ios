import SwiftUI
import UniformTypeIdentifiers

@main
struct UndertaleApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model, library: model.library)
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    enum Screen: Equatable {
        case home, playing, editingLayout, dojo, dojoBattle(DojoRun)
        // Only reached by the DEBUG launch argument, for screenshots.
        case page(SettingsView.Page), preview(pause: Bool)
    }

    @Published var screen = Screen.home
    @Published var showSettings = false
    var editAfterSettings = false
    let library = GameLibrary.shared

    init() {
        AppSettings.register()
        DojoScratch.removeLeftovers()
        ModLibrary.applyBundledDefaults()
        ControllerManager.shared.start()
        assert(GameViewController.pictureRectSelfCheck())
        assert(TouchLayout.selfCheck())
        #if DEBUG
        applyLaunchScreen()
        #endif
    }
}

#if DEBUG
extension AppModel {
    /// `-screen home|extras|settings|controls|controls-settings|dojo|mods|pause` opens that screen without a game.
    func applyLaunchScreen() {
        // Always written, so one screenshot's style does not carry over to the next.
        if UserDefaults.standard.string(forKey: "screen") != nil {
            var controls = ControlsSettings()
            controls.style = ControlsSettings.Style(rawValue: UserDefaults.standard.integer(forKey: "stick")) ?? .dpad
            let look = UserDefaults.standard.integer(forKey: "look")
            controls.portraitLook = look == 8 ? -1 : look // a launch argument cannot be negative
            controls.save()
        }
        switch UserDefaults.standard.string(forKey: "screen") {
        case "extras": screen = .page(.extras)
        case "settings": screen = .page(.main)
        case "mods": screen = .page(.mods)
        case "controls-settings": screen = .page(.controls)
        case "controls": screen = .preview(pause: false)
        case "pause": screen = .preview(pause: true)
        case "dojo":
            UserDefaults.standard.set(true, forKey: "dojo.spoilersAccepted")
            screen = .dojo
        default: break
        }
    }
}
#endif

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: GameLibrary

    var body: some View {
        Group {
            switch model.screen {
            case .home:
                HomeView(model: model, library: library)
            case .dojo:
                DojoView(start: { model.screen = .dojoBattle($0) }, close: { model.screen = .home })
            case .playing:
                game()
            case .editingLayout:
                game(editOnly: true)
            case .dojoBattle(let run):
                game(dojo: run)
            case .page(let page):
                SettingsView(page: page) { model.screen = .home }
            case .preview(let pause):
                game(preview: pause ? .pause : .controls)
            }
        }
        .onAppear { updateMusic(model.screen) }
        .onChange(of: model.screen) { _, screen in updateMusic(screen) }
        // A newly imported or removed game changes which song file there is.
        .onChange(of: library.hasImported) { MenuMusic.shared.update() }
        .sheet(isPresented: $model.showSettings, onDismiss: {
            if model.editAfterSettings {
                model.editAfterSettings = false
                model.screen = .editingLayout
            }
        }) {
            SettingsView { model.showSettings = false }
        }
        // While a game screen is up, GameViewController handles this itself.
        .onReceive(NotificationCenter.default.publisher(for: TouchControlsView.layoutDidRequestEdit)) { _ in
            guard model.screen == .home else { return }
            if model.showSettings {
                model.editAfterSettings = true
                model.showSettings = false
            } else {
                model.screen = .editingLayout
            }
        }
    }

    private func updateMusic(_ screen: AppModel.Screen) {
        switch screen {
        case .playing, .dojoBattle: MenuMusic.shared.inGame = true
        default: MenuMusic.shared.inGame = false
        }
    }

    private func game(editOnly: Bool = false, dojo: DojoRun? = nil,
                      preview: GameViewController.Preview? = nil) -> some View {
        GameScreen(editOnly: editOnly, dojo: dojo, preview: preview) { errorMessage in
            // A finished or quit practice battle goes back to the list.
            model.screen = dojo != nil && errorMessage == nil ? .dojo : .home
            library.message = errorMessage
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
    }
}

struct HomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: GameLibrary
    @State private var pickingFolder = false
    @State private var showSaves = false

    var body: some View {
        PixelScreen(title: "UNDERTALE", scene: .cave) {
            PixelBox {
                if library.hasGame {
                    PixelButton(title: "Play", icon: "icon_play") { model.screen = .playing }
                    PixelButton(title: "Battle Dojo", icon: "icon_dojo") { model.screen = .dojo }
                    PixelButton(title: "Settings", icon: "icon_settings") { model.showSettings = true }
                    PixelButton(title: "Saves", icon: "icon_saves") { showSaves = true }
                    if library.hasImported {
                        PixelButton(title: "Re-import game folder") { pickingFolder = true }
                    }
                } else {
                    Text("This app needs your own copy of Undertale. Copy the game folder from your computer to Files, then import it here.")
                        .font(Theme.font(.body))
                    PixelButton(title: "Import game folder") { pickingFolder = true }
                    PixelButton(title: "Settings") { model.showSettings = true }
                }
                if library.isImporting {
                    Text("Importing…").font(Theme.font(.body))
                }
            }
            Typewriter()
        }
        .disabled(library.isImporting)
        // Settings covers this screen and shows messages itself; the dialog waits until it closes.
        .pixelDialog(isPresented: Binding(
            get: { library.message != nil && !model.showSettings },
            set: { if !$0 { library.message = nil } }
        ), message: library.message ?? "", choices: [DialogChoice("OK")])
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): library.importGame(from: url)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .sheet(isPresented: $showSaves) { SavesView() }
    }
}
