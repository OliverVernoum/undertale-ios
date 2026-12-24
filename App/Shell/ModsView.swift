import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Mod files the user supplies. They are only copied next to data.win; the engine reads them there.
enum Mod: CaseIterable {
    case colour, mewMew, border, mewPicture

    var fileName: String {
        switch self {
        case .colour: return "colour_mod.win"
        case .mewMew: return "mewmew.pck"
        case .border: return "border_mod.win"
        case .mewPicture: return "mewmew_skin.png"
        }
    }
    /// Where the engine reads it: in the active game folder.
    var url: URL { GameLibrary.gameFolder.appendingPathComponent(fileName) }
    /// Where imports and removals go.
    var importedURL: URL { GameLibrary.importedFolder.appendingPathComponent(fileName) }
    /// From an update file; the engine prefers it.
    var isInPack: Bool { PackStore.shared.file(fileName) != nil }
    var isImported: Bool { FileManager.default.fileExists(atPath: url.path) }
    var isInstalled: Bool { isInPack || isImported }
}

@MainActor
final class ModLibrary: ObservableObject {
    /// Shared, so an import is still tracked if its screen is closed and reopened.
    static let shared = ModLibrary()
    static let colourCount = "mods.colourCount"

    @Published private(set) var isImporting = false
    @Published private(set) var message: String?

    /// Turns each built-in mod's setting on the first time it is seen; later choices win.
    static func applyBundledDefaults() {
        let defaults = UserDefaults.standard
        for mod in Mod.allCases {
            let done = "mods.bundledDefault.\(mod.fileName)"
            let file = GameLibrary.bundledFolder.appendingPathComponent(mod.fileName)
            guard !defaults.bool(forKey: done), FileManager.default.fileExists(atPath: file.path) else { continue }
            enable(mod)
            defaults.set(true, forKey: done)
        }
    }

    static func enable(_ mod: Mod) {
        let defaults = UserDefaults.standard
        switch mod {
        case .colour:
            defaults.set(true, forKey: Extras.colored)
        case .border:
            if !Extras.hasBorder { defaults.set(Int(BS_BORDER_DYNAMIC.rawValue), forKey: Extras.border) }
        case .mewMew:
            defaults.set(true, forKey: Extras.console)
        case .mewPicture:
            break // Extras.skin picks it up while no look has been chosen.
        }
    }

    func install(_ mod: Mod, from source: URL) {
        guard !isImporting, !bs_is_running(), !GameLibrary.usesBundled else { return }
        isImporting = true
        message = nil
        Task {
            defer { isImporting = false }
            do {
                let staged = try await Task.detached(priority: .userInitiated) {
                    try ModLibrary.stage(mod, from: source)
                }.value
                // Removes the staging copy, whether or not it was installed.
                defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
                let file = staged.appendingPathComponent(mod.fileName)
                let count = try Self.check(mod, file)
                // The import screen can be closed and a game started while the file is copying.
                guard !bs_is_running() else { throw ShellError("A game is running. Quit it and import again.") }
                guard !GameLibrary.usesBundled else { throw ShellError("The imported game was removed.") }
                try installFolder(file, at: mod.importedURL) // Works for a single file too.
                if mod == .colour { UserDefaults.standard.set(Int(count), forKey: Self.colourCount) }
                // Mad Mew Mew is reached from the Dojo, so importing it changes no setting.
                if mod != .mewMew { Self.enable(mod) }
                message = "Mod imported."
            } catch {
                message = "Import failed: \(importFailureReason(error))"
            }
        }
    }

    /// Throws if the file is unusable. For the colour mod, how many sprites it recolours.
    static func check(_ mod: Mod, _ file: URL) throws -> Int32 {
        GL.makeCurrent()
        switch mod {
        case .colour:
            let count = bs_probe_colour_mod(file.path, GameLibrary.dataWin.path)
            guard count > 0 else { throw ShellError("This is not a usable coloured-sprites mod.") }
            return count
        case .mewMew:
            guard bs_probe_mewmew(file.path) else { throw ShellError("This is not a usable Mad Mew Mew file.") }
        case .border:
            guard bs_probe_border_mod(file.path) > 0 else { throw ShellError("This is not a usable border mod.") }
        case .mewPicture:
            let header = try Data(contentsOf: file, options: .mappedIfSafe).prefix(4)
            guard header.elementsEqual([0x89, 0x50, 0x4E, 0x47]), UIImage(contentsOfFile: file.path) != nil
            else { throw ShellError("This is not a usable PNG picture.") }
        }
        return 0
    }

    func remove(_ mod: Mod) {
        guard !isImporting, !bs_is_running(), !GameLibrary.usesBundled else { return }
        do {
            try FileManager.default.removeItem(at: mod.url)
            message = "Mod removed."
        } catch {
            message = "Could not remove the mod: \(error.localizedDescription)"
        }
    }

    /// Copies the picked file into a staging folder. Runs off the main thread.
    nonisolated private static func stage(_ mod: Mod, from source: URL) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let staged = try makeStagingFolder(for: mod.importedURL)
        do {
            try coordinatedRead(source) {
                try FileManager.default.copyItem(at: $0, to: staged.appendingPathComponent(mod.fileName))
            }
        } catch {
            try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
            throw error
        }
        return staged
    }
}

struct ModsView: View {
    let back: () -> Void
    @ObservedObject private var library = ModLibrary.shared
    @AppStorage(ModLibrary.colourCount) private var colourCount = 0
    @State private var picking = Mod.colour
    @State private var showPicker = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        // Mod files must not change under a running game (Settings from the pause menu).
        let running = bs_is_running()
        let hasGame = GameLibrary.shared.hasGame
        let locked = running || !hasGame || library.isImporting
        PixelScreen(title: "MOD FILES", back: back, scene: .marsh) {
            if running {
                note("Quit the game to change mod files.")
            } else if !hasGame {
                note("Import the game folder first.")
            } else if GameLibrary.usesBundled {
                note("To import mods, first import a game folder in Settings.")
            }
            if library.isImporting {
                note("Importing…")
            } else if let message = library.message {
                note(message)
            }
            PixelBox(header: "Colour mod",
                     footer: "From a coloured-sprites mod. Enemies the mod lacks get a simple tint.") {
                if Mod.colour.isImported, !GameLibrary.usesBundled { note("Recolours \(colourCount) sprites") }
                buttons(.colour, choose: "Choose data.win or game.ios")
            }
            .disabled(locked)
            PixelBox(header: "Mad Mew Mew",
                     footer: "The file is only read, never run; if you have a .7z, unpack it on a computer first.") {
                if Mod.mewMew.isImported, !GameLibrary.usesBundled { note("Installed") }
                buttons(.mewMew, choose: "Choose MMMP.exe or .pck")
                if !GameLibrary.usesBundled {
                    if Mod.mewPicture.isImported { note("Picture added") }
                    buttons(.mewPicture, choose: "Add a picture (PNG)", remove: "Remove picture")
                }
            }
            .disabled(locked)
            PixelBox(header: "Border mod", footer: "Without this mod, borders are our own designs.") {
                if Mod.border.isImported, !GameLibrary.usesBundled { note("Installed") }
                buttons(.border, choose: "Choose data.win or game.ios")
            }
            .disabled(locked)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: picking == .mewPicture ? [.png] : [.item]) { result in
            if case .success(let url) = result { library.install(picking, from: url) }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.font(.body))
    }

    @ViewBuilder
    private func buttons(_ mod: Mod, choose: String, remove: String = "Remove") -> some View {
        if mod.isInPack { note("From an update file (see Settings)") }
        if GameLibrary.usesBundled {
            note(mod.isImported ? "Built in" : "Not included")
        } else {
            PixelButton(title: choose) {
                picking = mod
                showPicker = true
            }
            if mod.isImported {
                PixelButton(title: remove) { library.remove(mod) }
            }
        }
    }
}
