import AppKit
import UniformTypeIdentifiers
import WebKit

/// The window. The menus are the page in PC/ui; here is what a page cannot do: files, Steam, Discord. It answers the same messages as PC/Program.cs.
@main
final class Launcher: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    /// Of the app registered at discord.com/developers. It is public. Empty = the player types one in the settings.
    private static let discordId = ""
    private static let launcher = Launcher()

    private static let own = ProcessInfo.processInfo.environment["LAUNCHER_FOLDER"].map { URL(fileURLWithPath: $0) } ?? Installed.support.appendingPathComponent("UndertaleDeltaruneLauncher")
    private let own = Launcher.own, art = Launcher.own.appendingPathComponent("art"), look = Launcher.own.appendingPathComponent("look"), backups = Launcher.own.appendingPathComponent("Backups"), settingsFile = Launcher.own.appendingPathComponent("settings.json")
    private let files = Files()
    private var window: NSWindow!, view: WKWebView!, discord: Discord!, awake: NSObjectProtocol?
    private var settings: [String: Any] = [:], lastGames: NSDictionary?, lastSaves = "", discordStatus = "off", ready = false, extracting = false, made = 0, wantedArt: [[String: Any]]?

    static func main() {
        if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
        NSApplication.shared.delegate = launcher
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.mainMenu = menuBar()
        do {
            try FileManager.default.createDirectory(at: art, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: settingsFile.path) {
                let bytes = try Data(contentsOf: settingsFile)
                if let kept = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] { settings = kept }
                else { try bytes.write(to: settingsFile.appendingPathExtension("broken")) } // begins anew, keeps the old one
            }
        } catch { NSAlert(error: error).runModal() }
        for game in Installed.both { game.find(settings["folder." + game.id] as? String) }

        let options = WKWebViewConfiguration()
        options.websiteDataStore = .nonPersistent()
        options.mediaTypesRequiringUserActionForPlayback = []
        options.setURLSchemeHandler(files, forURLScheme: Files.scheme)
        options.userContentController.add(self, name: "launcher")
        let resources = Bundle.main.resourceURL!
        options.userContentController.addUserScript(WKUserScript(source: try! String(contentsOf: resources.appendingPathComponent("shim.js"), encoding: .utf8), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        files.folders = [Files.page: [resources.appendingPathComponent("ui")], "art.local": [art], "look.local": [look]]
        shareSongs()

        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), configuration: options)
        view.navigationDelegate = self
        view.underPageBackgroundColor = .black
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "UNDERTALE and DELTARUNE"
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentMinSize = NSSize(width: 760, height: 560)
        window.collectionBehavior = .fullScreenPrimary
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view) // keys and controllers reach the page
        NSApplication.shared.activate(ignoringOtherApps: true)

        discord = Discord { now in DispatchQueue.main.async { self.discordStatus = now; self.post(["discord": now]) } }
        view.load(URLRequest(url: URL(string: "\(Files.scheme)://\(Files.page)/index.html")!))
        if CommandLine.arguments.contains("--photograph") { DispatchQueue.main.asyncAfter(deadline: .now() + 9) { self.photograph() } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func menuBar() -> NSMenu {
        let bar = NSMenu(), name = "Undertale Launcher"
        func add(_ title: String, _ entries: [(String, Selector, String, NSEvent.ModifierFlags)?]) -> NSMenu {
            let menu = NSMenu(title: title), top = NSMenuItem()
            for entry in entries {
                guard let entry = entry else { menu.addItem(.separator()); continue }
                menu.addItem(withTitle: entry.0, action: entry.1, keyEquivalent: entry.2).keyEquivalentModifierMask = entry.3
            }
            top.submenu = menu
            bar.addItem(top)
            return menu
        }
        _ = add(name, [("About " + name, #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), nil,
            ("Hide " + name, #selector(NSApplication.hide(_:)), "h", .command), ("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), ("Show All", #selector(NSApplication.unhideAllApplications(_:)), "", []), nil,
            ("Quit " + name, #selector(NSApplication.terminate(_:)), "q", .command)])
        _ = add("Edit", [("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), nil,
            ("Cut", #selector(NSText.cut(_:)), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command), ("Paste", #selector(NSText.paste(_:)), "v", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command)])
        NSApplication.shared.windowsMenu = add("Window", [("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m", .command), ("Zoom", #selector(NSWindow.performZoom(_:)), "", []),
            ("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]), ("Close", #selector(NSWindow.performClose(_:)), "w", .command)])
        return bar
    }

    // ===[ The page ]===

    /// Nothing but its own page
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == Files.scheme && action.request.url?.host == Files.page ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { ready = false; webView.reload() }

    /// The songs are played from the games' own folders.
    private func shareSongs() {
        files.folders["ut.local"] = Installed.undertale.songFolders
        files.folders["dr.local"] = Installed.deltarune.songFolders
    }

    private func post(_ news: [String: Any]) {
        guard ready, let json = try? JSONSerialization.data(withJSONObject: news) else { return }
        view.evaluateJavaScript("chrome.webview.dispatchEvent(new MessageEvent('message', { data: \(String(decoding: json, as: UTF8.self)) }))")
    }
    private func toast(_ text: String) { post(["toast": text]) }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let from = message.frameInfo.securityOrigin
        guard from.protocol == Files.scheme, from.host == Files.page, let text = message.body as? String,
              let asked = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return }
        do { try answer(asked) } catch { toast("That did not work: " + error.localizedDescription) }
    }

    private func answer(_ message: [String: Any]) throws {
        func word(_ key: String) -> String? { message[key] as? String }
        let game = Installed.both.first { $0.id == word("game") }
        switch word("command") {
        case "ready":
            ready = true
            let looks = ((try? FileManager.default.contentsOfDirectory(atPath: look.path)) ?? []).filter { $0.hasPrefix("game_") }
            post(["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "", "settings": settings, "have": have(), "discord": discordStatus, "builtInId": Launcher.discordId != "",
                "look": looks, "games": games(), "saves": saves()])
            if lastGames == nil { let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in DispatchQueue.main.async { self?.watch() } }; RunLoop.main.add(timer, forMode: .common) }
            (lastGames, lastSaves) = ([:], "")
            watch()
        case "set":
            guard let key = word("key") else { return }
            settings[key] = message["value"]
            try keep()
        case "play":
            if let game = game, !NSWorkspace.shared.open(URL(string: "steam://rungameid/\(game.steamId)")!) { toast("Steam did not open. Is it installed?") } // through Steam, so that its overlay, cloud and hours work as always
        case "choose": if let game = game { choose(game) }
        case "backup": if let game = game { toast("Saved as " + (try game.backUp(to: backups))) }
        case "show":
            let folder = word("what") == "backups" ? backups : Installed.both.first { $0.id == word("what") }?.savesFolder
            if folder == backups { try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true) }
            if let folder = folder, FileManager.default.fileExists(atPath: folder.path) { NSWorkspace.shared.open(folder) } else { toast("There is no such folder yet.") }
        case "extract": extract(message["jobs"] as? [[String: Any]] ?? [])
        case "presence":
            discord.show(settings["discord"] as? Bool == false ? nil : Launcher.discordId != "" ? Launcher.discordId : settings["discordId"] as? String ?? "", word("details") ?? "", word("state") ?? "", message["start"] as? Int ?? 0)
        case "icon": dockIcon(word("id") ?? "")
        default: break
        }
    }

    private func keep() throws { try JSONSerialization.data(withJSONObject: settings).write(to: settingsFile, options: .atomic) }

    // ===[ The games ]===

    private func isRunning(_ game: Installed) -> Bool {
        let folder = game.folder.map { $0.resolvingSymlinksInPath().path }
        return NSWorkspace.shared.runningApplications.contains { app in
            if app.bundleIdentifier == game.bundleId { return true }
            guard let folder = folder, let path = app.bundleURL?.resolvingSymlinksInPath().path else { return false }
            return path == folder || path.hasPrefix(folder + "/")
        }
    }

    private func games() -> [String: Any] {
        Dictionary(uniqueKeysWithValues: Installed.both.map { ($0.id, ["folder": $0.folder?.path ?? NSNull(), "running": isRunning($0), "chapters": $0.chapters.keys.sorted()] as [String: Any]) })
    }

    private func saves() -> [String: Any] { Dictionary(uniqueKeysWithValues: Installed.both.map { ($0.id, $0.saves()) }) }

    /// Every two seconds: is a game running, did it save?
    private func watch() {
        let games = self.games()
        if lastGames != games as NSDictionary { lastGames = games as NSDictionary; post(["games": games]) }
        let stamp = Installed.both.map { $0.stamp() }.joined(separator: "||")
        if stamp != lastSaves { lastSaves = stamp; post(["saves": saves()]) }
        // Behind the game's window a Mac would put the launcher to sleep, and Discord would not hear of the next area
        let playing = Installed.both.contains(where: isRunning)
        if playing, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Discord shows the running game") }
        if !playing, let now = awake { ProcessInfo.processInfo.endActivity(now); awake = nil }
    }

    private func choose(_ game: Installed) {
        let panel = NSOpenPanel()
        panel.message = "The \(game.name) app, or the folder it is in"
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = game.folder ?? Installed.support.appendingPathComponent("Steam/steamapps/common")
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let chosen = panel.url else { return }
            guard game.find(chosen.path) else { self.toast("That does not look like \(game.name): there is no fitting game.ios in it."); return }
            self.settings["folder." + game.id] = chosen.path
            do { try self.keep() } catch { self.toast("That did not work: " + error.localizedDescription) }
            self.shareSongs()
            self.post(["settings": self.settings])
            self.watch()
        }
    }

    // ===[ Pictures and sounds, once for each version of the games ]===

    private func have() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: art.path)) ?? []).map { ($0 as NSString).deletingPathExtension } }

    private func extract(_ jobs: [[String: Any]]) {
        wantedArt = jobs // another folder was chosen meanwhile: that comes next
        if !extracting { extractNext() }
    }

    private func extractNext() {
        guard let jobs = wantedArt else { return }
        (wantedArt, extracting) = (nil, true)
        let work = jobs.compactMap { job in (job["chapter"] as? Int).flatMap { chapter in Installed.data(chapter).map { ArtJob(chapter: chapter, data: $0, lists: ["icons": job["icons"] as? String ?? "", "sounds": job["sounds"] as? String ?? ""]) } } }
        let own = self.own, art = self.art
        DispatchQueue.global(qos: .userInitiated).async {
            let done = Result { for job in work { try job.run(own: own, art: art) } }
            DispatchQueue.main.async {
                if case .failure(let problem) = done { self.toast("The pictures could not be made: " + problem.localizedDescription) }
                self.extracting = false
                self.made += 1
                self.post(["have": self.have(), "made": self.made])
                self.extractNext()
            }
        }
    }

    private func dockIcon(_ id: String) {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), let picture = NSImage(contentsOf: art.appendingPathComponent(id + ".png")) else { NSApplication.shared.applicationIconImage = nil; return }
        NSApplication.shared.applicationIconImage = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { all in
            NSGraphicsContext.current?.imageInterpolation = .none
            picture.draw(in: all.insetBy(dx: 50, dy: 50))
            return true
        }
    }

    // ===[ For the test on a build server ]===

    private func photograph() {
        var steps: [(TimeInterval, () -> Void)] = []
        func picture(_ name: String) {
            steps.append((2, { self.view.takeSnapshot(with: nil) { image, error in
                guard let bytes = image?.tiffRepresentation, let png = NSBitmapImageRep(data: bytes)?.representation(using: .png, properties: [:]) else { print("no picture of \(name): \(String(describing: error))"); return }
                try? png.write(to: self.own.appendingPathComponent(name + ".png"))
            } }))
        }
        func say(_ script: String, wait: Double = 0.5) { steps.append((wait, { self.view.evaluateJavaScript(script) { found, error in print(script, "=>", found ?? "", error ?? ""); fflush(stdout) } })) }
        say("JSON.stringify({ sound: audio.state, song: music.src, at: music.currentTime, length: music.duration, paused: music.paused, problem: music.error?.message, focus: document.hasFocus(), secure: isSecureContext, pads: typeof navigator.getGamepads, have: [...have], games: state.games, discord: state.discord })")
        for page in ["chooser", "home", "awards", "wardrobe", "garden", "saves", "settings"] { say("open('\(page)')", wait: 3); picture(page) }
        say("globalThis.played = null; play('0 snd_select').then(done => played = done); 0")
        say("game = 'undertale', open('home'), tell('play', { game }); 0")
        steps.append((8, {}))
        say("JSON.stringify([played, state.games, music.paused])")
        picture("running")
        steps.append((2, { NSApplication.shared.terminate(nil) }))
        var after = 0.0
        for (wait, step) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: step); after += wait }
    }
}

/// One data file, and what art (PC/art.c) shall take out of it.
struct ArtJob {
    let chapter: Int, data: URL, lists: [String: String]

    func run(own: URL, art: URL) throws {
        for kind in ["icons", "sounds"] {
            guard let list = lists[kind], !list.isEmpty else { continue }
            let done = own.appendingPathComponent("made-\(chapter)-\(kind).txt"), names = own.appendingPathComponent("list.txt")
            let mark = "1 \(try data.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)\n" + list
            if (try? String(contentsOf: done, encoding: .utf8)) == mark { continue }
            try list.write(to: names, atomically: true, encoding: .utf8)
            let tool = Process(), end = DispatchSemaphore(value: 0)
            tool.executableURL = Bundle.main.url(forAuxiliaryExecutable: "art")
            tool.arguments = [kind, names.path, data.path, art.path]
            tool.standardOutput = FileHandle.nullDevice
            tool.terminationHandler = { _ in end.signal() }
            try tool.run()
            if end.wait(timeout: .now() + 120) == .timedOut { tool.terminate(); continue }
            try mark.write(to: done, atomically: true, encoding: .utf8) // also when some are missing: not at every start
        }
    }
}
