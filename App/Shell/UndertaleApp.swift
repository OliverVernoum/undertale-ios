import SwiftUI
import UniformTypeIdentifiers

@main
struct UndertaleApp: App {
    @UIApplicationDelegateAdaptor(QuickStart.Delegate.self) private var delegate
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
        case home, chooser, deltaruneHome, playing, editingLayout, dojo, dojoBattle(DojoRun), awards, wardrobe, phone, garden, fanFights, fan(FanFight)
        // Only reached by the DEBUG launch argument, for screenshots.
        case page(SettingsView.Page), preview(pause: Bool), saves
    }

    @Published var screen = Screen.home
    /// The one whose home, settings and game are shown.
    @Published private(set) var game = Game.undertale
    @Published var showSettings = false
    private var known: [Game: (save: SaveSummary?, at: Date)] = [:]
    var editAfterSettings = false
    /// How a dojo run went.
    @Published var dojoResult: String?
    let library = GameLibrary.shared

    /// Where leaving a game or a sub-screen goes.
    var homeScreen: Screen { game == .undertale ? .home : .deltaruneHome }

    func save(of game: Game) -> SaveSummary? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "hosts") { // for the photographs
            return game == .undertale ? SaveSummary(title: "Save", name: "Chara", level: 3, place: "Waterfall", seconds: 3905, route: "No kills")
                : SaveSummary(title: "Chapter 2, slot 1", name: "Kris", level: 2, place: "Cyber City", seconds: 7505, route: nil)
        }
        #endif
        // Asked for with every change on the page
        if let known = known[game], Date().timeIntervalSince(known.at) < 1 { return known.save }
        let save = SaveSummary.newest(of: game, in: game.savesFolder)
        known[game] = (save, Date())
        return save
    }

    /// The start screens show where the player left off.
    func scene(of game: Game) -> MenuScene {
        MenuScene.of(save(of: game)?.place) ?? (game == .undertale ? .cave : .forge)
    }

    /// The game or fight that the heart is just falling into.
    @Published var starting: Screen?

    func begin(_ next: Screen) {
        guard starting == nil else { return }
        if UIAccessibility.isReduceMotionEnabled || UserDefaults.standard.bool(forKey: AppSettings.calm) { screen = next } else { starting = next }
    }

    func open(_ game: Game) {
        self.game = game
        Game.last = game
        screen = homeScreen
    }

    init() {
        AppSettings.register()
        Life.started()
        bs_set_pack_folder(PackStore.shared.folder.path)
        DojoScratch.removeLeftovers()
        ModLibrary.applyBundledDefaults()
        ControllerManager.shared.start()
        assert(GameViewController.pictureRectSelfCheck())
        assert(TouchLayout.selfCheck())
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "videotest") {
            print("VIDEO SELF-TEST:", String(cString: bs_video_self_test()))
            exit(0)
        }
        #endif
        if library.has(.deltarune) { screen = .chooser }
        #if DEBUG
        applyLaunchScreen()
        #endif
    }
}

#if DEBUG
extension AppModel {
    /// `-screen home|chooser|deltarune-home|deltarune-dojo|deltarune-saves|deltarune-controls|extras|settings|controls|controls-settings|dojo|mods|about|saves|awards|pause` opens that screen without a game.
    func applyLaunchScreen() {
        // Always written, so one screenshot's style does not carry over to the next.
        if UserDefaults.standard.string(forKey: "screen") != nil {
            var controls = ControlsSettings()
            controls.style = ControlsSettings.Style(rawValue: UserDefaults.standard.integer(forKey: "stick")) ?? .dpad
            let look = UserDefaults.standard.integer(forKey: "look")
            controls.portraitLook = look == 8 ? -1 : look // a launch argument cannot be negative
            controls.save()
        }
        // `-pack file` opens an update file, `-applypack file` also says yes.
        if let path = UserDefaults.standard.string(forKey: "pack") { UpdatePacks.shared.open(URL(fileURLWithPath: path)) }
        // `-iconipa in.ipa` writes in.ipa.new with the game's icon.
        if let path = UserDefaults.standard.string(forKey: "iconipa") {
            Task { do { try await Updater.pack(Data(contentsOf: URL(fileURLWithPath: path))).write(to: URL(fileURLWithPath: path + ".new"), options: .atomic) } catch { try? "\(error)".write(toFile: path + ".error", atomically: true, encoding: .utf8) } }
        }
        if let path = UserDefaults.standard.string(forKey: "applypack") {
            do {
                UpdatePacks.shared.apply(try UpdatePack.read(Data(contentsOf: URL(fileURLWithPath: path)), build: Updater.build))
            } catch { Updater.shared.message = error.localizedDescription }
        }
        switch UserDefaults.standard.string(forKey: "screen") {
        case "home": screen = .home
        case "chooser": screen = .chooser
        case "deltarune-home":
            game = .deltarune
            screen = .deltaruneHome
        case "extras": screen = .page(.extras)
        case "settings": screen = .page(.main)
        case "mods": screen = .page(.mods)
        case "about": screen = .page(.about)
        case "saves": screen = .saves
        case "awards": screen = .awards
        case "wardrobe":
            _ = AwardCenter.shared.unlock(ids: ["ut_ruins", "ut_snowdin", "ut_waterfall", "ut_core", "dr_ch1"])
            screen = .wardrobe
        case "phone": screen = .phone
        case "fan-fights": screen = .fanFights
        case "cats": screen = .fan(FanFight.all.last!)
        case "garden":
            game = .deltarune
            screen = .garden
        case "door":
            UserDefaults.standard.set(66, forKey: Extras.fun)
            screen = .page(.extras)
        case "controls-settings": screen = .page(.controls)
        case "controls": screen = .preview(pause: false)
        case "pause": screen = .preview(pause: true)
        case "deltarune-saves":
            game = .deltarune
            screen = .saves
        case "deltarune-controls":
            game = .deltarune
            screen = .preview(pause: false)
        case "deltarune-dojo":
            UserDefaults.standard.set(true, forKey: "deltarune.dojo.spoilersAccepted")
            game = .deltarune
            screen = .dojo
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
    @ObservedObject private var looks = LookMaker.shared

    init(model: AppModel, library: GameLibrary) {
        self.model = model
        self.library = library
    }

    var body: some View {
        Group {
            switch model.screen {
            case .home:
                HomeView(model: model, library: library)
            case .chooser:
                ChooserView(model: model)
            case .deltaruneHome:
                DeltaruneHomeView(model: model, library: library)
            case .dojo:
                DojoView(game: model.game, result: $model.dojoResult, start: { model.begin(.dojoBattle($0)) },
                         close: { model.screen = model.homeScreen })
            case .playing:
                game()
            case .editingLayout:
                game(editOnly: true)
            case .dojoBattle(let run):
                game(dojo: run)
            case .page(let page):
                SettingsView(page: page) { model.screen = model.homeScreen }
            case .saves:
                SavesView(game: model.game)
            case .wardrobe:
                WardrobeView { model.screen = model.homeScreen }
            case .awards:
                AwardsView(game: model.game) { model.screen = model.homeScreen }
            case .garden:
                GardenView { model.screen = model.homeScreen }
            case .fanFights:
                FanFightsView(library: library, play: { model.begin(.fan($0)) }) { model.screen = model.homeScreen }
            case .fan(let fight):
                game(fan: fight)
            case .phone:
                PhoneView { model.screen = model.homeScreen }
            case .preview(let pause):
                game(preview: pause ? .pause : .controls)
            }
        }
        .id(looks.look)
        .overlay {
            if let progress = looks.progress { LookProgress(progress: progress) }
        }
        .overlay(alignment: .bottom) {
            if model.starting == nil, looks.progress == nil, !isPlaying { Passersby(dark: model.game == .deltarune && model.screen != .chooser) }
        }
        .overlay {
            if let next = model.starting {
                BattleStart(dark: model.game == .deltarune, target: { next == .playing && model.game == .deltarune ? GameViewController.firstHeart() : nil }) {
                    model.screen = next
                    model.starting = nil
                }
            }
        }
        .updateDialogs(isActive: !model.showSettings && looks.progress == nil && library.message == nil
            && [.home, .chooser, .deltaruneHome, .wardrobe, .phone, .garden, .fanFights, .page(.extras)].contains(model.screen))
        .onOpenURL { UpdatePacks.shared.open($0) }
        .onReceive(QuickStart.shared.$wanted) { game in
            guard let game else { return }
            Task { // not while the value is still being set
                QuickStart.shared.wanted = nil
                // While a game is open, the app only comes to the front
                guard !isPlaying, looks.progress == nil, !library.isImporting, library.has(game) else { return }
                model.showSettings = false
                model.open(game)
                model.begin(.playing)
            }
        }
        .onAppear {
            updateMusic(model.screen)
            Idle.watch()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "battlestart") { model.begin(model.game == .deltarune ? .playing : .home) }
            #endif
            library.keepBuiltIn()
            looks.makeIfNeeded()
            Updater.shared.checkAtStart()
        }
        .onChange(of: library.isImporting) { looks.makeIfNeeded() }
        .onChange(of: model.screen) { _, screen in updateMusic(screen) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in QuickStart.offer(model) }
        // A newly imported or removed game changes which song file there is.
        .onChange(of: library.hasImported) { MenuMusic.shared.update() }
        .sheet(isPresented: $model.showSettings, onDismiss: {
            if model.editAfterSettings {
                model.editAfterSettings = false
                model.screen = .editingLayout
            }
        }) {
            SettingsView(game: model.game) { model.showSettings = false }
        }
        // While a game screen is up, GameViewController handles this itself.
        .onReceive(NotificationCenter.default.publisher(for: TouchControlsView.layoutDidRequestEdit)) { _ in
            guard model.screen == model.homeScreen else { return }
            if model.showSettings {
                model.editAfterSettings = true
                model.showSettings = false
            } else {
                model.screen = .editingLayout
            }
        }
    }

    private var isPlaying: Bool {
        switch model.screen {
        case .playing, .editingLayout, .dojoBattle, .fan, .preview: return true
        default: return false
        }
    }

    private func updateMusic(_ screen: AppModel.Screen) {
        // The title song is UNDERTALE's.
        MenuMusic.shared.songAllowed = screen == .chooser || model.game == .undertale
        switch screen {
        case .playing, .dojoBattle, .fan: MenuMusic.shared.inGame = true
        default: MenuMusic.shared.inGame = false
        }
    }

    private func game(editOnly: Bool = false, dojo: DojoRun? = nil, fan: FanFight? = nil,
                      preview: GameViewController.Preview? = nil) -> some View {
        GameScreen(game: fan == nil ? model.game : .deltarune, editOnly: editOnly, dojo: dojo, fan: fan, preview: preview) { errorMessage in
            // A finished or quit practice battle goes back to the list.
            if let dojo, errorMessage == nil {
                let tries = dojo.title.flatMap { DojoRecords.all()[$0]?.tries } ?? 0
                if !dojo.isPractice { Life.fought(GameViewController.dojoResult, tries: tries) }
                model.dojoResult = GameViewController.dojoResult.flatMap {
                    if let key = dojo.endless { return DojoRecords.endless(won: $0.won, key: key, practice: dojo.isPractice) }
                    return DojoRecords.finish($0, title: dojo.title, practice: dojo.isPractice)
                }
                if let day = dojo.challenge, GameViewController.dojoResult?.complete == true {
                    let log = ChallengeLog.load(model.game)
                    model.dojoResult = [model.dojoResult, "Challenge of the day: " + log.summary(today: day)].compactMap { $0 }.joined(separator: "\n")
                } else if dojo.rules.hits > 0, let result = GameViewController.dojoResult, result.hits >= dojo.rules.hits {
                    model.dojoResult = ["That was hit number \(dojo.rules.hits).", model.dojoResult].compactMap { $0 }.joined(separator: "\n")
                }
                let new = AwardCenter.shared.checkDojo().map { "Achievement: \($0.title)" }
                if !new.isEmpty { model.dojoResult = ([model.dojoResult].compactMap { $0 } + new).joined(separator: "\n") }
            }
            model.screen = errorMessage != nil ? model.homeScreen : dojo != nil ? .dojo : fan != nil ? .fanFights : model.homeScreen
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
        PixelScreen(title: "UNDERTALE", backTitle: "Games", back: library.has(.deltarune) ? { model.screen = .chooser } : nil, scene: model.scene(of: .undertale)) {
            PixelBox {
                if library.hasGame {
                    HomeButtons(model: model) { showSaves = true }
                    otherGame
                } else {
                    Text("This app needs your own copy of Undertale. Copy the game folder from your computer to Files, then import it here.")
                        .font(Theme.font(.body))
                    PixelButton(title: "Import game folder") { pickingFolder = true }
                    PixelButton(title: "Settings") { model.showSettings = true }
                    otherGame
                }
                if library.isImporting {
                    Text("Importing…").font(Theme.font(.body))
                }
            }
            HomeCorner(model: model)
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

    @ViewBuilder private var otherGame: some View {
        if !library.has(.deltarune) { PixelButton(title: "Add DELTARUNE") { model.open(.deltarune) } }
    }
}
