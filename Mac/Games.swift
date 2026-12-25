import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// One of the two games as Steam has installed it. Its folder is only read.
final class Installed {
    let id: String, name: String, steamId: Int
    private(set) var folder: URL? // nil = not found
    private(set) var data: URL?, chapters: [Int: URL] = [:]

    private init(_ id: String, _ steamId: Int) { self.id = id; self.steamId = steamId; name = id.uppercased() }

    static let undertale = Installed("undertale", 391540), deltarune = Installed("deltarune", 1671210)
    static let both = [undertale, deltarune]
    /// Another one in the self test.
    static var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    var bundleId: String { "com.tobyfox." + id }
    var savesFolder: URL { Installed.support.appendingPathComponent(bundleId) }

    /// The data of UNDERTALE, or of a chapter of DELTARUNE.
    static func data(_ chapter: Int) -> URL? { chapter == 0 ? undertale.data : deltarune.chapters[chapter] }

    /// Where the page may read songs.
    var songFolders: [URL] { [data].compactMap { $0?.deletingLastPathComponent() } + chapters.sorted { $0.key < $1.key }.flatMap { [$0.value.deletingLastPathComponent(), $0.value.deletingLastPathComponent().deletingLastPathComponent()] } }

    private static func chapter(_ folder: String) -> Int? {
        folder.range(of: "^chapter_?[1-9](?![0-9])", options: [.regularExpression, .caseInsensitive]) == nil ? nil : folder.first(where: \.isNumber)?.wholeNumberValue
    }

    /// GameMaker keeps the data in Name.app/Contents/Resources/game.ios. How DELTARUNE lays out its chapters may change, so they are searched.
    static func look(in folder: URL) -> (data: URL?, chapters: [Int: URL]) {
        let top = folder.resolvingSymlinksInPath()
        var data: (URL, Int)?, chapters: [Int: (URL, Int)] = [:], seen = 0
        guard let files = FileManager.default.enumerator(at: top, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return (nil, [:]) }
        while let file = files.nextObject() as? URL, seen < 50000 { // somebody may choose a whole disk
            seen += 1
            if files.level > 9 { files.skipDescendants(); continue }
            guard ["game.ios", "data.win"].contains(file.lastPathComponent) else { continue }
            let depth = files.level * 2 + (file.lastPathComponent == "game.ios" ? 0 : 1) // the nearest one, and rather the Mac's own
            let folders = file.deletingLastPathComponent().pathComponents.suffix(files.level - 1)
            if let chapter = folders.compactMap(chapter).last {
                if depth < chapters[chapter]?.1 ?? Int.max { chapters[chapter] = (file, depth) }
            } else if depth < data?.1 ?? Int.max { data = (file, depth) }
        }
        return (data?.0, chapters.mapValues { $0.0 })
    }

    /// Whether this is the game; then it is used.
    private func use(_ folder: URL) -> Bool {
        let found = Installed.look(in: folder)
        guard self === Installed.undertale ? found.data != nil && found.chapters.isEmpty : !found.chapters.isEmpty else { return false }
        (self.folder, data, chapters) = (folder, found.data, found.chapters)
        return true
    }

    /// `chosen` by the player, or else where Steam says it is. False = the chosen one is not this game.
    @discardableResult func find(_ chosen: String?) -> Bool {
        if let chosen = chosen, use(URL(fileURLWithPath: chosen)) { return true }
        if folder == nil { _ = Installed.libraries().contains { library in Installed.inLibrary(library, steamId).map(use) ?? false } }
        return false
    }

    // ===[ Steam's own lists, which are text: "key"  "value" ]===

    private static func values(_ file: URL, _ key: String) -> [String] {
        guard let bytes = try? Data(contentsOf: file) else { return [] }
        let text = String(decoding: bytes, as: UTF8.self), find = try! NSRegularExpression(pattern: "\"\(key)\"\\s+\"((?:[^\"\\\\]|\\\\.)*)\"", options: .caseInsensitive)
        return find.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { text[Range($0.range(at: 1), in: text)!].replacingOccurrences(of: "\\\\", with: "\\") }
    }

    static func libraries() -> [URL] {
        let steam = support.appendingPathComponent("Steam")
        var paths = [steam.path]
        for list in ["steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"] { for path in values(steam.appendingPathComponent(list), "path") where !paths.contains(path) { paths.append(path) } }
        return paths.map { URL(fileURLWithPath: $0) }
    }

    static func inLibrary(_ library: URL, _ id: Int) -> URL? {
        guard let name = values(library.appendingPathComponent("steamapps/appmanifest_\(id).acf"), "installdir").first, !["", ".", ".."].contains(name), !name.contains("/") else { return nil }
        return library.appendingPathComponent("steamapps/common/" + name)
    }

    // ===[ Saves ]===

    private func saveFiles() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: savesFolder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey], options: .skipsHiddenFiles)) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }.sorted { $0.path < $1.path }
    }

    /// Changes when the game saves.
    func stamp() -> String { saveFiles().map { "\($0.lastPathComponent)\((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }.joined(separator: "|") }

    /// What the menus read: names and texts.
    func saves() -> [String: String] {
        var found: [String: String] = [:]
        for file in saveFiles() where file.lastPathComponent.range(of: #"^(file\d+|undertale\.ini|system_information_\d+|filech\d+_\d+|dr\.ini)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            guard (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 <= 1_000_000, let bytes = try? Data(contentsOf: file) else { continue } // a save is about 20 kB
            found[file.lastPathComponent.lowercased()] = String(decoding: bytes, as: UTF8.self)
        }
        return found
    }

    /// A zip with a copy of every save. Returns its name.
    func backUp(to backups: URL) throws -> String {
        let files = saveFiles()
        if files.isEmpty { throw Problem("There are no saves yet.") }
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let title = "\(name) \(date.string(from: Date()))"
        var path = backups.appendingPathComponent(title + ".zip"), n = 2
        while FileManager.default.fileExists(atPath: path.path) { path = backups.appendingPathComponent("\(title) (\(n)).zip"); n += 1 }
        let part = path.appendingPathExtension("part"), zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-q", "-X", "-j", part.path] + files.map(\.path)
        try zip.run()
        zip.waitUntilExit()
        if zip.terminationStatus != 0 { try? FileManager.default.removeItem(at: part); throw Problem("The backup could not be written.") }
        try FileManager.default.moveItem(at: part, to: path)
        return path.lastPathComponent
    }
}
