import Combine
import Foundation
import OpenGLES
import UIKit

/// Reads through NSFileCoordinator so that cloud-backed items are downloaded first.
func coordinatedRead<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
    var coordinationError: NSError?
    var result: Result<T, Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
        result = Result { try body(readURL) }
    }
    if let coordinationError { throw coordinationError }
    guard let outcome = result else { throw ShellError("Could not read \(url.lastPathComponent).") }
    return try outcome.get()
}

/// Files directly inside a folder, with legacy ".name.icloud" placeholders mapped to their real names.
func folderFiles(_ folder: URL) throws -> [URL] {
    let items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
    return items.compactMap { item in
        if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return nil }
        var name = item.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(".icloud") {
            name = String(name.dropFirst().dropLast(".icloud".count))
        }
        if name.hasPrefix(".") { return nil }
        return folder.appendingPathComponent(name)
    }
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

/// A full disk is the likely failure with large files, so say it plainly.
func importFailureReason(_ error: Error) -> String {
    let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
    let full = (error as? CocoaError)?.code == .fileWriteOutOfSpace
        || (underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(ENOSPC))
    return full ? "Not enough free space on this device. Free some space and try again." : error.localizedDescription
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

@MainActor
final class GameLibrary: ObservableObject {
    static let shared = GameLibrary()

    // The plain names are UNDERTALE's; `for:` picks a game.

    /// The only UNDERTALE folder that is ever written to.
    nonisolated static var importedFolder: URL { Game.undertale.importedFolder }
    /// Files built into the app. Read-only: read in place, never copied or changed.
    nonisolated static var bundledFolder: URL { Game.undertale.bundledFolder }
    /// An imported game wins over the built-in one.
    nonisolated static func dataWin(for game: Game) -> URL {
        let folder = hasData(game.importedFolder) ? game.importedFolder : game.bundledFolder
        return folder.appendingPathComponent("data.win")
    }
    nonisolated private static func hasData(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("data.win").path)
    }
    nonisolated static var usesBundled: Bool { !hasData(importedFolder) && hasData(bundledFolder) }
    /// The active folder: an imported game wins over the built-in one.
    nonisolated static var gameFolder: URL { usesBundled ? bundledFolder : importedFolder }
    nonisolated static var dataWin: URL { gameFolder.appendingPathComponent("data.win") }
    nonisolated static var hasBundled: Bool { hasData(bundledFolder) }

    @Published private(set) var hasImported = GameLibrary.hasData(GameLibrary.importedFolder)
    var hasGame: Bool { hasImported || Self.hasBundled }
    @Published private(set) var hasImportedDeltarune = GameLibrary.hasData(Game.deltarune.importedFolder)
    func has(_ game: Game) -> Bool {
        game == .undertale ? hasGame : hasImportedDeltarune || Self.hasData(game.bundledFolder)
    }
    nonisolated private static var deltaruneMusic: URL {
        Game.deltarune.importedFolder.appendingPathComponent("mus", isDirectory: true)
    }
    /// The imported DELTARUNE has no music folder, or most of it is missing.
    @Published private(set) var missingSongs = GameLibrary.lacksSongs()
    nonisolated private static func lacksSongs() -> Bool {
        hasData(Game.deltarune.importedFolder)
            && ((try? FileManager.default.contentsOfDirectory(atPath: deltaruneMusic.path))?.count ?? 0) < 100
    }
    /// 0...1 while DELTARUNE is being copied.
    @Published private(set) var progress: Double?
    private var copying: Task<(URL, DeltaruneTree.Plan), Error>?
    @Published private(set) var isImporting = false
    @Published var message: String?

    func importGame(from folder: URL) {
        guard !isImporting, !bs_is_running() else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let (staged, oggCount) = try await Task.detached(priority: .userInitiated) {
                    try GameLibrary.stage(from: folder)
                }.value
                defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
                try validate(staged.appendingPathComponent("data.win"), as: .undertale)
                try excludeFromBackup(staged)
                // The user's mods live in the folder about to be replaced. On APFS these copies take no space.
                for mod in Mod.allCases where FileManager.default.fileExists(atPath: mod.importedURL.path) {
                    try FileManager.default.copyItem(at: mod.importedURL,
                                                     to: staged.appendingPathComponent(mod.fileName))
                }
                try installFolder(staged, at: Self.importedFolder)
                try excludeFromBackup(Self.importedFolder)
                hasImported = true
                // A full Steam install has about 210.
                message = oggCount < 100
                    ? "Game imported, but only \(oggCount) music files were found, so music will be missing. Re-import the complete game folder to fix this."
                    : "Game imported with \(oggCount) music and sound files."
            } catch {
                message = "Import failed: \(importFailureReason(error))"
            }
        }
    }

    /// Updates come without any game. So a build with one inside puts it, its mods and its look where they stay when the app is replaced.
    /// Once for each build; on the device's own disk these copies take no space.
    func keepBuiltIn() {
        let key = "library.keptBuiltIn", build = "\(Updater.version) \(Updater.build)"
        guard Self.hasBundled, !isImporting, !bs_is_running(), UserDefaults.standard.string(forKey: key) != build else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                try await Task.detached(priority: .userInitiated) { try GameLibrary.copyBuiltIn() }.value
                try excludeFromBackup(Self.importedFolder)
                hasImported = true
                LookMaker.keptBuiltIn()
                UserDefaults.standard.set(build, forKey: key)
            } catch {
                message = "Could not keep a copy of the built-in game, so do not update yet: \(importFailureReason(error))"
            }
        }
    }

    nonisolated private static func copyBuiltIn() throws {
        let fm = FileManager.default
        let files = try folderFiles(bundledFolder).filter { !["README.txt", "licences.txt"].contains($0.lastPathComponent) }
        let isLook: (URL) -> Bool = { $0.lastPathComponent.hasPrefix("game_") }
        func install(_ files: [URL], at target: URL) throws {
            let staged = try makeStagingFolder(for: target)
            defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
            for file in files { try fm.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent)) }
            try installFolder(staged, at: target)
        }
        if usesBundled {
            try install(files.filter { !isLook($0) }, at: importedFolder)
        } else { // the player's own import stays; only mods it does not have are added
            for mod in Mod.allCases where !fm.fileExists(atPath: mod.importedURL.path) {
                let file = bundledFolder.appendingPathComponent(mod.fileName)
                if fm.fileExists(atPath: file.path) { try fm.copyItem(at: file, to: mod.importedURL) }
            }
        }
        let look = files.filter(isLook)
        if !look.isEmpty { try install(look, at: LookMaker.folder) }
    }

    /// Deletes the imported game and its mods. Saves are elsewhere and stay.
    func useBuiltInGame() {
        guard !isImporting, !bs_is_running(), Self.hasBundled else { return }
        do {
            try FileManager.default.removeItem(at: Self.importedFolder)
            hasImported = false
            message = "Using the built-in game."
        } catch {
            message = "Could not remove the imported game: \(error.localizedDescription)"
        }
    }

    /// Copies the whole tree aside, checks every chapter, and only then replaces the old copy.
    /// `musicOnly` adds the shared music to a game that was imported without it.
    func importDeltarune(from folder: URL, musicOnly: Bool = false) {
        guard !isImporting, !bs_is_running() else { return }
        isImporting = true
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = true // a locked phone stops the copy
        let report: @Sendable (Double) -> Void = { value in
            Task { @MainActor in GameLibrary.shared.report(value) }
        }
        let copy = Task.detached(priority: .userInitiated) {
            try GameLibrary.stageDeltarune(from: folder, musicOnly: musicOnly, progress: report)
        }
        copying = copy
        Task {
            defer {
                isImporting = false
                progress = nil
                copying = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                let (staged, plan) = try await copy.value
                defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
                if copy.isCancelled { throw CancellationError() }
                if musicOnly {
                    try installFolder(staged, at: Self.deltaruneMusic)
                    missingSongs = false
                    message = "\(plan.songs) music files added."
                    return
                }
                try validate(staged.appendingPathComponent("data.win"), as: .deltarune)
                for chapter in plan.chapters {
                    try validate(staged.appendingPathComponent("chapter\(chapter)_windows/data.win"),
                                 as: .deltarune, chapter: chapter)
                }
                try excludeFromBackup(staged)
                try installFolder(staged, at: Game.deltarune.importedFolder)
                try excludeFromBackup(Game.deltarune.importedFolder)
                hasImportedDeltarune = true
                missingSongs = Self.lacksSongs()
                message = "DELTARUNE imported, chapters \(plan.chapters.map { String($0) }.joined(separator: ", ")). "
                    + (missingSongs ? "Only \(plan.songs) music files were found, so music will be missing. Use Add music folder."
                                    : "\(plan.songs) music files found.")
            } catch is CancellationError {
                message = "Import cancelled. Nothing was changed."
            } catch {
                message = "Import failed: \(importFailureReason(error))"
            }
        }
    }

    func cancelImport() { copying?.cancel() }

    private func report(_ value: Double) {
        if let progress { self.progress = max(progress, value) }
    }

    nonisolated private static func stageDeltarune(from folder: URL, musicOnly: Bool,
                                                   progress: @Sendable (Double) -> Void) throws -> (URL, DeltaruneTree.Plan) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        return try coordinatedRead(folder) { folder in
            let fm = FileManager.default
            let plan = try musicOnly ? DeltaruneTree.musicPlan(picked: folder) : DeltaruneTree.plan(picked: folder)
            let total = max(1, plan.bytes)
            let target = musicOnly ? deltaruneMusic : Game.deltarune.importedFolder
            let staged = try makeStagingFolder(for: target)
            do {
                let space = try? target.deletingLastPathComponent()
                    .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                try DeltaruneTree.checkSpace(needed: plan.bytes,
                                             available: space?.volumeAvailableCapacityForImportantUsage)
                var done: Int64 = 0
                for file in plan.files {
                    try Task.checkCancellation()
                    let destination = staged.appendingPathComponent(file.path)
                    try fm.createDirectory(at: destination.deletingLastPathComponent(),
                                           withIntermediateDirectories: true)
                    try coordinatedRead(file.source) { try fm.copyItem(at: $0, to: destination) }
                    done += file.size
                    progress(Double(done) / Double(total))
                }
            } catch {
                try? fm.removeItem(at: staged.deletingLastPathComponent())
                throw error
            }
            return (staged, plan)
        }
    }

    private func validate(_ dataWin: URL, as game: Game, chapter: Int? = nil) throws {
        GL.makeCurrent()
        var name = [CChar](repeating: 0, count: 128)
        let version = bs_probe(dataWin.path, &name, Int32(name.count))
        let gameName = name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        let part = chapter.map { "Chapter \($0): " } ?? ""
        guard version != 0 else { throw ShellError(part + "The data file is not a usable GameMaker data.win.") }
        guard game.accepts(wad: version, internalName: gameName) else {
            let wanted = game == .undertale ? "Undertale 1.08" : "DELTARUNE"
            throw ShellError(part + "This is not \(wanted) (found \"\(gameName)\", WAD \(version)).")
        }
    }

    private func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    /// Copies the wanted files into a staging folder. Runs off the main thread.
    nonisolated private static func stage(from folder: URL) throws -> (URL, Int) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        return try coordinatedRead(folder) { folder in
            var byName: [String: URL] = [:]
            for file in try folderFiles(folder) {
                byName[file.lastPathComponent.lowercased()] = file
            }
            guard let data = byName["data.win"] ?? byName["game.ios"] ?? byName["game.unx"] else {
                throw ShellError("No data.win, game.ios or game.unx in that folder. Pick the folder that directly contains the game data.")
            }
            var copies: [(source: URL, name: String)] = [(data, "data.win")]
            var oggCount = 0
            for (lower, file) in byName {
                if lower.hasSuffix(".ogg") {
                    copies.append((file, file.lastPathComponent))
                    oggCount += 1
                } else if ["options.ini", "credits.txt", "splash.png"].contains(lower) {
                    copies.append((file, lower))
                }
            }

            let staged = try makeStagingFolder(for: importedFolder)
            do {
                for copy in copies {
                    try coordinatedRead(copy.source) {
                        try FileManager.default.copyItem(at: $0, to: staged.appendingPathComponent(copy.name))
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
                throw error
            }
            return (staged, oggCount)
        }
    }
}
