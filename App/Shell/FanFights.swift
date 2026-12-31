import SwiftUI
import UniformTypeIdentifiers

extension GameLibrary {
    /// From a zip or the game's folder. Which fight it is, its data.win says.
    func importFanFight(from source: URL) async -> String {
        guard !isImporting, !bs_is_running() else { return "Something else is being copied. Try again in a moment." }
        do {
            let staged = try await Task.detached(priority: .userInitiated) { try GameLibrary.stageFanFight(from: source) }.value
            defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
            GL.makeCurrent()
            var name = [CChar](repeating: 0, count: 128)
            let page = try? String(contentsOf: staged.appendingPathComponent("fight.txt"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard page != nil || bs_probe(staged.appendingPathComponent("data.win").path, &name, Int32(name.count)) != 0 else {
                throw ShellError("The data.win in it cannot be read by this app.")
            }
            let found = page ?? name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            guard let fight = FanFight.all.first(where: { $0.isPage ? $0.id == page : page == nil && $0.internalName == found }) else {
                throw ShellError("This is not one of the fights on this page (found \"\(found)\").")
            }
            try excludeFromBackup(staged)
            try installFolder(staged, at: fight.importedFolder)
            try excludeFromBackup(fight.importedFolder)
            return "\(fight.name) is ready."
        } catch {
            return "Import failed: \(importFailureReason(error))"
        }
    }

    nonisolated private static func stageFanFight(from source: URL) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        return try coordinatedRead(source) { source in
            let staged = try makeStagingFolder(for: URL.applicationSupportDirectory.appendingPathComponent("Fan/new", isDirectory: true))
            do {
                if (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let files = try folderFiles(source).filter { FanFight.takes($0.lastPathComponent) }
                    guard files.contains(where: { ["data.win", "fight.txt"].contains($0.lastPathComponent.lowercased()) }) else { throw ShellError("There is no data.win in that folder.") }
                    for file in files {
                        try coordinatedRead(file) { try FileManager.default.copyItem(at: $0, to: staged.appendingPathComponent(file.lastPathComponent.lowercased())) }
                    }
                } else {
                    let zip = try Data(contentsOf: source, options: .mappedIfSafe)
                    guard let entries = try? IpaIcon.read(zip).0 else { throw ShellError("This zip cannot be read.") }
                    let members = Set(FanFight.members(of: entries.map(\.name)))
                    guard !members.isEmpty else { throw ShellError("There is no data.win in that zip.") }
                    for entry in entries where members.contains(entry.name) {
                        let file = (entry.name.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent.lowercased()
                        try autoreleasepool { try (entry.size == 0 ? Data() : IpaIcon.contents(of: entry, in: zip)).write(to: staged.appendingPathComponent(file)) }
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
                throw error
            }
            return staged
        }
    }

    /// As keepBuiltIn does for UNDERTALE: updates come without any game.
    nonisolated static func keepBuiltInFanFights() throws {
        for fight in FanFight.all where !fight.isPage where fight.isHere && !fight.isImported {
            let staged = try makeStagingFolder(for: fight.importedFolder)
            defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
            for file in try folderFiles(fight.bundledFolder) { try FileManager.default.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent)) }
            try installFolder(staged, at: fight.importedFolder)
            try excludeFromBackup(fight.importedFolder)
        }
    }
}

struct FanFightsView: View {
    @ObservedObject var library: GameLibrary
    let play: (FanFight) -> Void
    let close: () -> Void
    @State private var picking = false
    @State private var copying = false
    @State private var message: String?
    @State private var warning: FanFight?

    var body: some View {
        PixelScreen(title: "FAN FIGHTS", back: { if !copying { close() } }, scene: .ruins) {
            PixelBox {
                Text("Boss fights made by fans, here with their creators' permission. Each is a game of its own, with its own saves.").font(Theme.font(.body))
                ForEach(FanFight.all) { fight in
                    if fight.isHere {
                        PixelButton(title: fight.name, detail: fight.detail, icon: "icon_dojo", roomy: true) { if fight.isPage { warning = fight } else { play(fight) } }
                    } else {
                        Text("\(fight.name)\n\(fight.detail)\nNot added yet.").font(Theme.font(.body)).foregroundStyle(.gray)
                    }
                }
            }
            PixelBox {
                if copying { Text("Copying…").font(Theme.font(.body)) }
                PixelButton(title: "Add a fan fight", detail: "From its zip or its Windows folder") { picking = true }
            }
        }
        .disabled(copying)
        .pixelDialog(isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }), message: message ?? "", choices: [DialogChoice("OK")])
        .pixelDialog(isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } }), message: FanFight.warning,
                     choices: [DialogChoice("Start") { [warning] in if let warning { play(warning) } }, DialogChoice("Cancel")])
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .folder]) { result in
            switch result {
            case .success(let url):
                copying = true
                Task {
                    message = await library.importFanFight(from: url)
                    copying = false
                }
            case .failure(let error): message = error.localizedDescription
            }
        }
    }
}
