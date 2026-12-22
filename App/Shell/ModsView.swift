import SwiftUI
import UniformTypeIdentifiers

/// Mod files the user supplies. They are only copied next to data.win; the engine reads them there.
enum Mod: CaseIterable {
    case colour, mewMew, border

    var fileName: String {
        switch self {
        case .colour: return "colour_mod.win"
        case .mewMew: return "mewmew.pck"
        case .border: return "border_mod.win"
        }
    }
    var url: URL { GameLibrary.gameFolder.appendingPathComponent(fileName) }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: url.path) }
}

@MainActor
final class ModLibrary: ObservableObject {
    /// Shared, so an import is still tracked if its screen is closed and reopened.
    static let shared = ModLibrary()
    static let colourCount = "mods.colourCount"

    @Published private(set) var isImporting = false
    @Published private(set) var message: String?

    func install(_ mod: Mod, from source: URL) {
        guard !isImporting, !bs_is_running() else { return }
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
                GL.makeCurrent()
                var count: Int32 = 0
                switch mod {
                case .colour:
                    count = bs_probe_colour_mod(file.path, GameLibrary.dataWin.path)
                    guard count > 0 else { throw ShellError("This is not a usable coloured-sprites mod.") }
                case .mewMew:
                    guard bs_probe_mewmew(file.path) else { throw ShellError("This is not a usable Mad Mew Mew file.") }
                case .border:
                    guard bs_probe_border_mod(file.path) > 0 else { throw ShellError("This is not a usable border mod.") }
                }
                // The import screen can be closed and a game started while the file is copying.
                guard !bs_is_running() else { throw ShellError("A game is running. Quit it and import again.") }
                try installFolder(file, at: mod.url) // Works for a single file too.
                if mod == .colour {
                    UserDefaults.standard.set(Int(count), forKey: Self.colourCount)
                    UserDefaults.standard.set(true, forKey: Extras.colored)
                }
                if mod == .border, !Extras.hasBorder {
                    UserDefaults.standard.set(Int(BS_BORDER_DYNAMIC.rawValue), forKey: Extras.border)
                }
                message = "Mod imported."
            } catch {
                message = "Import failed: \(importFailureReason(error))"
            }
        }
    }

    func remove(_ mod: Mod) {
        guard !isImporting, !bs_is_running() else { return }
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

        let staged = try makeStagingFolder(for: mod.url)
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
    @ObservedObject private var library = ModLibrary.shared
    @AppStorage(ModLibrary.colourCount) private var colourCount = 0
    @State private var picking = Mod.colour
    @State private var showPicker = false

    var body: some View {
        // Mod files must not change under a running game (Settings from the pause menu).
        let running = bs_is_running()
        let hasGame = FileManager.default.fileExists(atPath: GameLibrary.dataWin.path)
        Form {
            if running {
                Text("Quit the game to change mods.")
            } else if !hasGame {
                Text("Import the game folder first.")
            }
            if library.isImporting {
                ProgressView("Importing…")
            } else if let message = library.message {
                Text(message)
            }
            Section {
                if Mod.colour.isInstalled { Text("Recolours \(colourCount) sprites") }
                buttons(.colour, choose: "Choose data.win or game.ios")
            } header: {
                Text("Colour mod")
            } footer: {
                Text("From a coloured-sprites mod. Enemies the mod lacks get a simple tint.")
            }
            Section {
                if Mod.mewMew.isInstalled { Text("Installed") }
                buttons(.mewMew, choose: "Choose MMMP.exe or .pck")
            } header: {
                Text("Mad Mew Mew")
            } footer: {
                Text("The file is only read, never run; if you have a .7z, unpack it on a computer first.")
            }
            Section {
                if Mod.border.isInstalled { Text("Installed") }
                buttons(.border, choose: "Choose data.win or game.ios")
            } header: {
                Text("Border mod")
            } footer: {
                Text("Without this mod, borders are our own designs.")
            }
        }
        .disabled(running || !hasGame || library.isImporting)
        .navigationTitle("Mods")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { library.install(picking, from: url) }
        }
    }

    @ViewBuilder
    private func buttons(_ mod: Mod, choose: String) -> some View {
        Button(choose) {
            picking = mod
            showPicker = true
        }
        if mod.isInstalled {
            Button("Remove", role: .destructive) { library.remove(mod) }
        }
    }
}
