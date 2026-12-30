import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

struct ShellError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Atomically puts the staged folder at `target`; on failure `target` is left as it was.
func installFolder(_ staged: URL, at target: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fm.fileExists(atPath: target.path) {
        _ = try fm.replaceItemAt(target, withItemAt: staged)
    } else {
        try fm.moveItem(at: staged, to: target)
    }
}

/// A fresh empty folder on the same volume as `target`.
func makeStagingFolder(for target: URL) throws -> URL {
    let fm = FileManager.default
    let parent = target.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true)
    let staged = temp.appendingPathComponent(target.lastPathComponent, isDirectory: true)
    try fm.createDirectory(at: staged, withIntermediateDirectories: true)
    return staged
}

func excludeFromBackup(_ url: URL) throws {
    var url = url
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
}

/// The games the app can hold. UNDERTALE's folders and keys must never change: saves live there.
enum Game: String, CaseIterable, Decodable {
    case undertale, deltarune

    var name: String { self == .undertale ? "UNDERTALE" : "DELTARUNE" }

    /// Extras, mods, the dojo, Mew Mew, title music, area walls and text entry all depend on UNDERTALE's own data.
    var hasUndertaleFeatures: Bool { self == .undertale }

    func accepts(wad: Int32, internalName: String) -> Bool {
        switch self {
        case .undertale: return wad == 16 && internalName.uppercased() == "UNDERTALE"
        case .deltarune: return (wad == 16 || wad == 17) && internalName.uppercased().contains("DELTARUNE")
        }
    }

    // MARK: Folders

    /// The only game folder that is ever written to.
    var importedFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent(self == .undertale ? "Game" : "Game-deltarune",
                                                               isDirectory: true)
    }
    /// Files built into the app. Read-only.
    var bundledFolder: URL {
        let root = Bundle.main.bundleURL.appendingPathComponent("Bundled", isDirectory: true)
        return self == .undertale ? root : root.appendingPathComponent("deltarune", isDirectory: true)
    }
    /// Visible in the Files app. All DELTARUNE chapters share one, never inside UNDERTALE's.
    var savesFolder: URL {
        URL.documentsDirectory.appendingPathComponent(self == .undertale ? "Saves" : "Saves DELTARUNE",
                                                      isDirectory: true)
    }
    var backupsFolder: URL {
        URL.documentsDirectory.appendingPathComponent(
            self == .undertale ? "Save Backups" : "Save Backups DELTARUNE", isDirectory: true)
    }

    // MARK: Save files

    /// May a picked file of this (lower case) name be copied into the saves?
    func takesSave(named name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !["win", "ios", "unx", "ogg", "exe", "dll", "png"].contains(ext) else { return false }
        if self == .undertale { return true }
        return !name.hasPrefix(".") && name.count <= 64 && !["dat", "mp4", "zip"].contains(ext)
            && !name.unicodeScalars.contains { $0.value < 32 || "/\\:".unicodeScalars.contains($0) }
    }

    /// The saves in a zip, without its folders, so nothing can land beside them.
    func saves(inZip zip: Data) throws -> [String: Data] {
        guard let entries = try? IpaIcon.read(zip).0 else { throw ShellError("This zip cannot be read. Nothing was changed.") }
        var found: [String: Data] = [:]
        for entry in entries where !entry.name.hasSuffix("/") {
            let name = (entry.name.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent.lowercased()
            guard takesSave(named: name), self == .deltarune || isKnownSave(name) else { continue }
            guard entry.packed < 1 << 20, entry.size < 1 << 20 else { throw ShellError("\(name) is too large for a save. Nothing was changed.") }
            guard let data = entry.size == 0 ? Data() : try? IpaIcon.contents(of: entry, in: zip) else { throw ShellError("\(name) in the zip is damaged. Nothing was changed.") }
            found[name] = data
        }
        return found
    }

    /// At least one of these must be picked, so that a wrong folder is not merged into the saves.
    func isKnownSave(_ name: String) -> Bool {
        switch self {
        case .undertale:
            return ["file0", "file8", "file9", "undertale.ini", "config.ini"].contains(name)
                || name.hasPrefix("system_information_") || name.hasPrefix("extras_") && name.hasSuffix(".ini")
        case .deltarune:
            return name.hasPrefix("filech") || name == "dr.ini" || name == "true_config.ini"
                || (name.hasSuffix(".ini") && (name.hasPrefix("keyconfig_") || name.hasPrefix("config_")))
        }
    }

    // MARK: Last played

    private static let lastKey = "game.last"
    static var last: Game {
        get { UserDefaults.standard.string(forKey: lastKey).flatMap(Game.init(rawValue:)) ?? .undertale }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: lastKey) }
    }
}

/// A battle game made by fans, added with its creator's permission. Its files are the player's own and never part of the public app.
/// Runs like DELTARUNE does: none of UNDERTALE's extras, a save folder of its own. The Android app has the same list (FanFight.java).
struct FanFight: Identifiable, Equatable {
    let id, name, detail: String
    /// The name inside its data.win. "" = a page instead of a game of GameMaker's, see WebFight.
    let internalName: String
    var isPage: Bool { internalName.isEmpty }
    static let warning = "This fight has flashing lights and disturbing pictures. Its loading takes a moment."

    static let all = [
        FanFight(id: "disbelief", name: "Disbelief Papyrus", detail: "UNDERTALE: Disbelief, by FlamesAtGames", internalName: "DISBELIEF"),
        FanFight(id: "scampton", name: "Scampton the Great", detail: "DELTARUNE: Chapter Rewritten, by The Winterer and team", internalName: "Scampton_The_Great"),
        FanFight(id: "cats", name: "Here Come the Cats", detail: "DELTARUNE, by Paledoptera, with songs by Waitress", internalName: ""),
    ]

    var importedFolder: URL { URL.applicationSupportDirectory.appendingPathComponent("Fan/\(id)", isDirectory: true) }
    /// Only in builds for one's own device.
    var bundledFolder: URL { Bundle.main.bundleURL.appendingPathComponent("Bundled/fan/\(id)", isDirectory: true) }
    var savesFolder: URL { URL.documentsDirectory.appendingPathComponent("Saves \(name)", isDirectory: true) }

    private func hasData(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(isPage ? "index.pck" : "data.win").path) }
    var isImported: Bool { hasData(importedFolder) }
    var isHere: Bool { isImported || hasData(bundledFolder) }
    var folder: URL { isImported ? importedFolder : bundledFolder }
    var dataWin: URL { folder.appendingPathComponent("data.win") }

    /// What a fan game may bring; programs never.
    static func takes(_ name: String) -> Bool {
        let name = name.lowercased()
        return isOfPage(name) || ["data.win", "options.ini"].contains(name) || name.hasSuffix(".ogg") || name.hasPrefix("audiogroup") && name.hasSuffix(".dat")
    }

    /// Of a fight that is a page; its fight.txt has the fight's id.
    static func isOfPage(_ name: String) -> Bool { name == "fight.txt" || name.range(of: #"^index(\.[a-z.]+)?\.(html|js|wasm|pck)$"#, options: .regularExpression) != nil }

    /// The names in a zip that belong to the game in it: those beside the first data.win, or beside a page's fight.txt.
    static func members(of names: [String]) -> [String] {
        let split = names.map { name -> (name: String, folder: String, file: String) in
            let path = name.replacingOccurrences(of: "\\", with: "/") as NSString
            return (name, path.deletingLastPathComponent, path.lastPathComponent)
        }
        guard let folder = split.first(where: { ["data.win", "fight.txt"].contains($0.file.lowercased()) })?.folder else { return [] }
        return split.filter { $0.folder == folder && takes($0.file) }.map(\.name)
    }
}

/// Finds and checks DELTARUNE's folder tree. Only reads.
enum DeltaruneTree {
    struct File {
        let source: URL
        /// Relative to the game folder.
        let path: String
        let size: Int64
    }

    struct Plan {
        let files: [File]
        let chapters: [Int]
        /// How many .ogg files the shared music folder has. A full copy has more than 300.
        let songs: Int
        var bytes: Int64 { files.reduce(0) { $0 + $1.size } }
    }

    private struct Entry {
        let name: String
        let url: URL
        let isFolder: Bool
        let size: Int64
    }

    /// Windows programs and archives; everything else may be game data.
    private static let skipped: Set<String> = ["exe", "dll", "pdb", "zip", "rar", "7z"]

    static func chapter(ofFolder name: String) -> Int? {
        let lower = name.lowercased()
        guard lower.hasPrefix("chapter"), lower.hasSuffix("_windows") else { return nil }
        return Int(lower.dropFirst("chapter".count).dropLast("_windows".count))
    }

    /// Hidden files and symlinks are left out, so nothing outside the folder is ever followed.
    private static func entries(_ folder: URL) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return try items.compactMap { item in
            let values = try item.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { return nil }
            var name = item.lastPathComponent
            var size = Int64(values.fileSize ?? 0)
            // A file that is only in iCloud yet; reading it under its real name downloads it.
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(".icloud".count))
                size = 0
            }
            if name.isEmpty || name.hasPrefix(".") || name.contains("/") { return nil }
            return Entry(name: name, url: folder.appendingPathComponent(name),
                         isFolder: values.isDirectory == true, size: size)
        }.sorted { $0.name < $1.name }
    }

    private static func hasChapters(_ list: [Entry]) -> Bool {
        list.contains { $0.isFolder && chapter(ofFolder: $0.name) != nil }
    }

    private static func looksLikeMac(_ list: [Entry]) -> Bool {
        list.contains {
            let name = $0.name.lowercased()
            return name.hasSuffix(".app") || name == "game.ios" || name == "contents"
                || (name.hasPrefix("chapter") && name.hasSuffix("_mac"))
        }
    }

    private static func isMusicFolder(_ entry: Entry) -> Bool {
        entry.isFolder && entry.name.lowercased().hasPrefix("mus")
    }

    private static func songs(in list: [Entry]) -> Int {
        list.filter { !$0.isFolder && $0.name.lowercased().hasSuffix(".ogg") }.count
    }

    /// The music folder with the most songs. Unzipping and moving can leave it as "mus 2", as mus/mus or beside the game.
    private static func music(near lists: [[Entry]]) throws -> [Entry] {
        var found: [[Entry]] = []
        for folder in lists.joined().filter(isMusicFolder) {
            let inside = try entries(folder.url)
            found.append(inside)
            found += try inside.filter(isMusicFolder).map { try entries($0.url) }
        }
        return found.max { songs(in: $0) < songs(in: $1) } ?? []
    }

    /// Only the music, for a game that was imported without it. `picked` is the music folder or one that holds it.
    static func musicPlan(picked: URL) throws -> Plan {
        let list = try entries(picked)
        let best = songs(in: list) > 0 ? list : try music(near: [list])
        let files = best.filter { !$0.isFolder && $0.name.lowercased().hasSuffix(".ogg") }
            .map { File(source: $0.url, path: $0.name, size: $0.size) }
        guard !files.isEmpty else { throw ShellError("No music found. Pick the folder called mus.") }
        return Plan(files: files, chapters: [], songs: files.count)
    }

    /// `picked` may be the game folder or the folder one level above it.
    static func plan(picked: URL) throws -> Plan {
        var list = try entries(picked)
        var around = [list]
        if !hasChapters(list) {
            let below = try list.filter(\.isFolder).map { try entries($0.url) }
            let games = below.filter(hasChapters)
            if games.count > 1 {
                throw ShellError("There is more than one DELTARUNE folder in there. Pick the one you want.")
            }
            guard let found = games.first else {
                if looksLikeMac(list) || below.contains(where: looksLikeMac) {
                    throw ShellError("This is the Mac copy of DELTARUNE. Copy the game from a Windows PC instead.")
                }
                throw ShellError("No DELTARUNE game found. Pick the folder that holds data.win and chapter1_windows.")
            }
            list = found
            around.append(found)
        }
        guard list.contains(where: { !$0.isFolder && $0.name.lowercased() == "data.win" }) else {
            throw ShellError("data.win is missing from the game folder. Copy the whole DELTARUNE folder again.")
        }

        var files: [File] = []
        var chapters: [Int] = []
        func add(_ list: [Entry], under prefix: String) throws {
            for entry in list {
                if entry.isFolder {
                    var name = entry.name
                    let inside = try entries(entry.url)
                    if prefix.isEmpty, let number = chapter(ofFolder: name) {
                        guard inside.contains(where: { !$0.isFolder && $0.name.lowercased() == "data.win" }) else {
                            throw ShellError("Chapter \(number) is incomplete: \(name) has no data.win. Copy the whole DELTARUNE folder again.")
                        }
                        chapters.append(number)
                        name = name.lowercased()
                    }
                    try add(inside, under: prefix + name + "/")
                } else if !skipped.contains((entry.name as NSString).pathExtension.lowercased()) {
                    let name = entry.name.lowercased() == "data.win" ? "data.win" : entry.name
                    files.append(File(source: entry.url, path: prefix + name, size: entry.size))
                }
            }
        }
        try add(list.filter { !isMusicFolder($0) }, under: "")
        let music = try music(near: around)
        try add(music, under: "mus/")
        return Plan(files: files, chapters: chapters.sorted(), songs: songs(in: music))
    }

    /// `available` is nil when the system cannot say.
    static func checkSpace(needed: Int64, available: Int64?) throws {
        // shortcut: assumes a full copy, though APFS may clone files already on the device; ask for less if that refuses good imports.
        let wanted = needed + 100_000_000
        if let available, available < wanted {
            throw ShellError("Not enough free space: DELTARUNE needs about \(wanted / 1_000_000) MB and \(available / 1_000_000) MB is free.")
        }
    }
}
