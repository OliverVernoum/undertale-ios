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
    enum Screen: Equatable { case home, playing, editingLayout, dojo, dojoBattle(DojoRun) }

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
    }
}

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
            }
        }
        .sheet(isPresented: $model.showSettings, onDismiss: {
            if model.editAfterSettings {
                model.editAfterSettings = false
                model.screen = .editingLayout
            }
        }) {
            NavigationStack {
                SettingsView { model.showSettings = false }
            }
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

    private func game(editOnly: Bool = false, dojo: DojoRun? = nil) -> some View {
        GameScreen(editOnly: editOnly, dojo: dojo) { errorMessage in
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
        // Settings covers this screen and shows messages itself; the alert waits until it closes.
        ScrollView {
            VStack(spacing: 16) {
                Text("Undertale")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                if library.hasGame {
                    button("Play", prominent: true) { model.screen = .playing }
                    button("Battle Dojo") { model.screen = .dojo }
                    button("Settings") { model.showSettings = true }
                    button("Import / Export saves") { showSaves = true }
                    if library.hasImported {
                        Button("Re-import game folder") { pickingFolder = true }
                            .font(.footnote)
                            .padding(.top, 8)
                    }
                } else {
                    Text("This app needs your own copy of Undertale. Copy the game folder from your computer to Files, then import it here.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    button("Import game folder", prominent: true) { pickingFolder = true }
                    button("Settings") { model.showSettings = true }
                }
                if library.isImporting {
                    ProgressView("Importing…")
                }
            }
            .frame(maxWidth: 360)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .disabled(library.isImporting)
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): library.importGame(from: url)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .sheet(isPresented: $showSaves) {
            NavigationStack {
                SavesView()
            }
        }
        .alert("Undertale", isPresented: Binding(
            get: { library.message != nil && !model.showSettings },
            set: { if !$0, !model.showSettings { library.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
    }

    @ViewBuilder
    private func button(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        let base = Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        if prominent {
            base.buttonStyle(.borderedProminent)
        } else {
            base.buttonStyle(.bordered)
        }
    }
}
