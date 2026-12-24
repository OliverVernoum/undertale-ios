import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// A .utpack: a property list with pictures, lists and mod files, made by tools/make_pack.py. Never code: iOS only runs what is signed with the app.
struct UpdatePack: Decodable {
    let format: Int
    let name: String
    let version: Int
    let notes: String?
    /// The oldest build of the app that knows everything in it.
    let minBuild: Int?
    let files: [String: Data]

    static let largest = 400_000_000
    static let marks = "marks.txt", lists = "lists.json"
    static let mods: Set<String> = ["colour_mod.win", "border_mod.win", "mewmew.pck", "mewmew_skin.png"]

    /// What the app shows that is not a picture.
    struct Lists: Decodable {
        struct Rush: Decodable {
            let name: String
            /// As in the dojo's list; "Chapter 2: Name" where two have the same.
            let fights: [String]
        }
        /// By a Game's raw value.
        let rushes: [String: [Rush]]?
        /// The frame of an area in portrait, by its number in HandheldView: red, green, blue.
        let areas: [String: [Int]]?

        static func read(_ data: Data) throws -> Lists {
            guard let lists = try? JSONDecoder().decode(Lists.self, from: data),
                  (lists.areas ?? [:]).allSatisfy({ Int($0.key) != nil && $0.value.count == 3 && $0.value.allSatisfy((0...255).contains) }),
                  (lists.rushes ?? [:]).keys.allSatisfy({ Game(rawValue: $0) != nil }) else { throw ShellError("\(UpdatePack.lists) is damaged.") }
            return lists
        }
    }

    static func read(_ data: Data, build: Int) throws -> UpdatePack {
        guard let pack = try? PropertyListDecoder().decode(UpdatePack.self, from: data), !pack.name.isEmpty, !pack.files.isEmpty else {
            throw ShellError("This is not an update file, or it is damaged. Download it again.")
        }
        guard pack.format == 1, pack.minBuild ?? 0 <= build, pack.files.keys.allSatisfy(isKnown) else {
            throw ShellError("\(pack.name) needs a newer version of the app. Update the app first.")
        }
        if let lists = pack.files[lists] { _ = try Lists.read(lists) }
        if let awards = pack.files[Award.file] { _ = try Award.read(awards) }
        return pack
    }

    /// Also keeps every file inside the folder.
    private static func isKnown(_ file: String) -> Bool {
        file == marks || file == lists || file == Award.file || mods.contains(file)
            || file.range(of: "^[a-z0-9_]{1,60}\\.png$", options: .regularExpression) != nil
    }
}

/// The files of all applied packs, in one folder that wins over the app's own and the game's. Those are never changed.
struct PackStore {
    struct Applied: Codable, Equatable {
        let name: String
        let version: Int
        var files: [String]
    }

    static let shared = PackStore(root: .applicationSupportDirectory)
    /// Of the shared store. Read once and after every change.
    private(set) static var lists = shared.readLists()
    static func reload() { lists = shared.readLists() }

    let root: URL
    var folder: URL { root.appendingPathComponent("Packs", isDirectory: true) }
    /// As it was before the last change.
    private var before: URL { root.appendingPathComponent("Packs before", isDirectory: true) }
    private static let index = "applied.json"

    var applied: [Applied] {
        (try? Data(contentsOf: folder.appendingPathComponent(Self.index))).flatMap { try? JSONDecoder().decode([Applied].self, from: $0) } ?? []
    }
    var canUndo: Bool { FileManager.default.fileExists(atPath: before.path) }

    func file(_ name: String) -> URL? {
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func readLists() -> UpdatePack.Lists? {
        file(UpdatePack.lists).flatMap { try? Data(contentsOf: $0) }.flatMap { try? UpdatePack.Lists.read($0) }
    }

    /// Adds the pack to the others; it replaces an earlier version of itself. `check` throws if a file is unusable, and then nothing changes.
    func install(_ pack: UpdatePack, check: (URL) throws -> Void) throws {
        try change { staged in
            let fm = FileManager.default
            var list = applied
            if fm.fileExists(atPath: folder.path) {
                for file in list where file.name != pack.name {
                    for name in file.files where pack.files[name] == nil {
                        try fm.copyItem(at: folder.appendingPathComponent(name), to: staged.appendingPathComponent(name))
                    }
                }
            }
            for (name, data) in pack.files {
                let url = staged.appendingPathComponent(name)
                try data.write(to: url)
                try check(url)
            }
            // Every file belongs to the pack that brought it last.
            list.removeAll { $0.name == pack.name }
            for i in list.indices { list[i].files.removeAll { pack.files[$0] != nil } }
            list.removeAll { $0.files.isEmpty }
            list.append(Applied(name: pack.name, version: pack.version, files: pack.files.keys.sorted()))
            try JSONEncoder().encode(list).write(to: staged.appendingPathComponent(Self.index))
        }
    }

    func removeAll() throws { try change { _ in } }

    func undo() throws {
        try installFolder(before, at: folder)
        try excludeFromBackup(folder)
    }

    private func change(_ fill: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let staged = try makeStagingFolder(for: folder), old = try makeStagingFolder(for: before)
        defer { for url in [staged, old] { try? fm.removeItem(at: url.deletingLastPathComponent()) } }
        try fill(staged)
        for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try fm.copyItem(at: file, to: old.appendingPathComponent(file.lastPathComponent))
        }
        try installFolder(old, at: before)
        try installFolder(staged, at: folder)
        try excludeFromBackup(before)
        try excludeFromBackup(folder)
    }
}
