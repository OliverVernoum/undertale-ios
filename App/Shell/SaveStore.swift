import SwiftUI
import UniformTypeIdentifiers

enum SaveStore {
    /// Visible in the Files app.
    static var savesFolder: URL { Game.undertale.savesFolder }

    static func prepare(_ game: Game = .undertale) throws {
        try FileManager.default.createDirectory(at: game.savesFolder, withIntermediateDirectories: true)
    }

    static func saveFiles(_ game: Game = .undertale) -> [URL] {
        ((try? folderFiles(game.savesFolder)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Newest first.
    static func backups(_ game: Game = .undertale) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: game.backupsFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private static func backUpCurrent(_ game: Game) throws {
        guard !saveFiles(game).isEmpty else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        try FileManager.default.createDirectory(at: game.backupsFolder, withIntermediateDirectories: true)
        // copyItem refuses to overwrite, so an earlier backup can never be lost.
        try FileManager.default.copyItem(at: game.savesFolder,
                                         to: game.backupsFolder.appendingPathComponent(formatter.string(from: Date())))
    }

    /// Merges the picked files (or the files in picked folders) into the saves, after a backup.
    /// The caller must make sure the game is not running.
    static func importSaves(from urls: [URL], game: Game = .undertale) throws -> Int {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        try prepare(game)
        let staged = try makeStagingFolder(for: game.savesFolder)
        defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
        for file in saveFiles(game) {
            try fm.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent))
        }

        var imported: [String] = []
        func take(_ source: URL) throws {
            // PC file names are case-insensitive; the game asks for lower case.
            let name = source.lastPathComponent.lowercased()
            if name.hasSuffix(".zip") {
                for (name, data) in try coordinatedRead(source, { try game.saves(inZip: Data(contentsOf: $0)) }) {
                    try data.write(to: staged.appendingPathComponent(name))
                    imported.append(name)
                }
                return
            }
            guard game.takesSave(named: name) else { return }
            let target = staged.appendingPathComponent(name)
            try coordinatedRead(source) { readURL in
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: readURL, to: target)
            }
            imported.append(name)
        }
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                try coordinatedRead(url) { folder in
                    for file in try folderFiles(folder) { try take(file) }
                }
            } else {
                try take(url)
            }
        }
        guard imported.contains(where: game.isKnownSave) else {
            throw ShellError(game == .undertale
                ? "No Undertale save files found (file0, undertale.ini, …). Nothing was changed."
                : "No DELTARUNE save files found (filech1_0, dr.ini, …). Nothing was changed.")
        }
        try backUpCurrent(game)
        try installFolder(staged, at: game.savesFolder)
        return imported.count
    }

    /// Makes the saves exactly match the backup, after backing up what is there now.
    static func restore(_ backup: URL, game: Game = .undertale) throws {
        let fm = FileManager.default
        let staged = try makeStagingFolder(for: game.savesFolder)
        defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
        for file in try folderFiles(backup) {
            try fm.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent))
        }
        try backUpCurrent(game)
        try installFolder(staged, at: game.savesFolder)
    }
}

struct SavesView: View {
    var game = Game.undertale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var files: [URL] = []
    @State private var summaries: [SaveSummary] = []
    @State private var backups: [Backup] = []
    @State private var picking = false
    @State private var busy = false
    @State private var restoreCandidate: URL?
    @State private var message: String?
    /// Imported or restored so often: whoever is on the page has a word about it.
    @State private var changes = 0

    var body: some View {
        PixelScreen(title: "SAVES", backTitle: "Done", back: { if !busy { dismiss() } }, scene: .ruins) {
            Host(game == .undertale ? "saves" : "saves.deltarune", choice: String(changes))
            PixelBox(footer: "Pick the save files, a zip of them, or the folder holding them (on Windows: %LOCALAPPDATA%\\\(game.name)). Files with the same name are replaced, after your current saves are backed up.") {
                PixelButton(title: "Import PC saves") { picking = true }
                if !files.isEmpty {
                    // A system share button: reached by touch, not by controller.
                    ShareLink(items: files) {
                        Text("Export saves")
                            .font(Theme.font(.body))
                            .foregroundStyle(Color(Theme.orange))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(Rectangle().strokeBorder(Color(Theme.orange), lineWidth: 3))
                    }
                    .padding(.leading, 24)
                    .simultaneousGesture(TapGesture().onEnded { MenuMusic.shared.blip(BS_MENU_SELECT) })
                }
            }
            ForEach(summaries, id: \.title) { SaveBox(save: $0) }
            if game == .deltarune {
                PixelBox(header: "Steam Cloud", footer: "Opens Steam's own page in your browser. Sign in there, find DELTARUNE, download the files called filech… and dr.ini, then import them above. Steam does not let this app send saves back.") {
                    PixelButton(title: "Get saves from Steam") {
                        if let page = URL(string: "https://store.steampowered.com/account/remotestorage") { openURL(page) }
                    }
                }
            }
            if summaries.isEmpty {
                PixelBox { Text(files.isEmpty ? "No saves yet. The game makes the first one at a save point." : "\(files.count) files, and no save the app can read yet.").font(Theme.font(.body)).foregroundStyle(Color(Theme.grey)) }
            }
            PixelBox(header: "Backups (choose to restore)") {
                if backups.isEmpty { Text("None yet").font(Theme.font(.body)).foregroundStyle(Color(Theme.grey)) }
                ForEach(backups, id: \.url) { backup in
                    PixelButton(title: backup.title, detail: backup.detail, boxed: false, spoken: ["Restore backup", backup.title, backup.detail].compactMap { $0 }.joined(separator: ", ")) {
                        restoreCandidate = backup.url
                    }
                }
            }
        }
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .onAppear(perform: reload)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data, .folder],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                let game = game
                run {
                    let count = try SaveStore.importSaves(from: urls, game: game)
                    return "Imported \(count) file\(count == 1 ? "" : "s")."
                } then: { Life.imported = true }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .pixelDialog(isPresented: Binding(get: { restoreCandidate != nil },
                                          set: { if !$0 { restoreCandidate = nil } }),
                     message: "Replace current saves with this backup? Current saves are backed up first.",
                     choices: restoreChoices)
        .pixelDialog(isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
                     message: message ?? "", choices: [DialogChoice("OK")])
    }

    private var restoreChoices: [DialogChoice] {
        // Captured now: choosing closes the dialog, which clears restoreCandidate.
        let backup = restoreCandidate
        let game = game
        return [DialogChoice("Restore") {
            guard let backup else { return }
            run {
                try SaveStore.restore(backup, game: game)
                return "Backup restored."
            } then: { Life.restored = true }
        }, DialogChoice("Cancel")]
    }

    private func reload() {
        files = SaveStore.saveFiles(game)
        summaries = SaveSummary.all(of: game, in: game.savesFolder)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "hosts") { // for the photographs
            summaries = [SaveSummary(title: "Save", name: "Chara", level: 3, place: "Waterfall", seconds: 3905, route: "No kills"),
                         SaveSummary(title: "Chapter 4, slot 2, finished", name: "KRIS", level: 1, place: nil, seconds: 1800, route: nil)]
        }
        #endif
        backups = SaveStore.backups(game).map { Backup($0, game: game) }
    }

    private func run(_ work: @escaping @Sendable () throws -> String, then done: @escaping @MainActor () -> Void) {
        guard !busy, !bs_is_running() else { return }
        busy = true
        Task { @MainActor in
            do {
                message = try await Task.detached(priority: .userInitiated, operation: work).value
                done()
                changes += 1
            } catch {
                message = error.localizedDescription
            }
            reload()
            busy = false
        }
    }
}

/// A backup by when it was made and what is in it.
private struct Backup {
    let url: URL, title: String, detail: String?

    init(_ url: URL, game: Game) {
        self.url = url
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        title = formatter.date(from: url.lastPathComponent).map { SaveSummary.moment($0) } ?? url.lastPathComponent
        let save = SaveSummary.newest(of: game, in: url)
        detail = save.map { [$0.whereabouts, "LV \($0.level)", $0.time].filter { !$0.isEmpty }.joined(separator: ", ") }
    }
}

/// One save as the games show it when they ask whether to save.
private struct SaveBox: View {
    let save: SaveSummary

    var body: some View {
        PixelBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(save.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text("LV \(save.level)").frame(maxWidth: .infinity)
                    Text(save.clock).frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let place = save.place { Text(place) }
                Text([save.title, save.route].compactMap { $0 }.joined(separator: ", ")).font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
            }
            .font(Theme.font(.body))
            .padding(6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(save.title): \(save.name), \(save.detail)")
    }
}
