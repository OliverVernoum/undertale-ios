import Combine
import Foundation
import OpenGLES

struct ShellError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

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
    nonisolated static var gameFolder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Game", isDirectory: true)
    }
    nonisolated static var dataWin: URL { gameFolder.appendingPathComponent("data.win") }

    @Published private(set) var hasGame = FileManager.default.fileExists(atPath: GameLibrary.dataWin.path)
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
                try validate(staged.appendingPathComponent("data.win"))
                try excludeFromBackup(staged)
                // The user's mods live in the folder about to be replaced. On APFS these copies take no space.
                for mod in Mod.allCases where mod.isInstalled {
                    try FileManager.default.copyItem(at: mod.url, to: staged.appendingPathComponent(mod.fileName))
                }
                try installFolder(staged, at: Self.gameFolder)
                try excludeFromBackup(Self.gameFolder)
                hasGame = true
                // A full Steam install has about 210.
                message = oggCount < 100
                    ? "Game imported, but only \(oggCount) music files were found, so music will be missing. Re-import the complete game folder to fix this."
                    : "Game imported with \(oggCount) music and sound files."
            } catch {
                message = "Import failed: \(importFailureReason(error))"
            }
        }
    }

    private func validate(_ dataWin: URL) throws {
        GL.makeCurrent()
        var name = [CChar](repeating: 0, count: 128)
        let version = bs_probe(dataWin.path, &name, Int32(name.count))
        let gameName = name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        guard version != 0 else { throw ShellError("The data file is not a usable GameMaker data.win.") }
        guard version == 16, gameName.uppercased() == "UNDERTALE" else {
            throw ShellError("This is not Undertale 1.08 (found \"\(gameName)\", WAD \(version)).")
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

            let staged = try makeStagingFolder(for: gameFolder)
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
