import SwiftUI
import UIKit

/// Opens .utpack files and applies them when the player agrees.
@MainActor
final class UpdatePacks: ObservableObject {
    static let shared = UpdatePacks()

    /// Read and waiting for a yes. It is asked for on the start screens and in Settings, so a running game ends first.
    @Published var pending: UpdatePack?
    @Published private(set) var applied = PackStore.shared.applied
    @Published private(set) var canUndo = PackStore.shared.canUndo

    func open(_ url: URL) {
        guard url.isFileURL else { return }
        Task {
            do {
                pending = try await Task.detached(priority: .userInitiated) { try UpdatePacks.read(url) }.value
            } catch {
                Updater.shared.message = error.localizedDescription
            }
        }
    }

    nonisolated private static func read(_ url: URL) throws -> UpdatePack {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try coordinatedRead(url) { file in
            guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= UpdatePack.largest else { throw ShellError("This file is too large.") }
            return try Data(contentsOf: file)
        }
        // iOS puts a copy there when another app sends the file.
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
        return try UpdatePack.read(data, build: Updater.build)
    }

    func apply(_ pack: UpdatePack) {
        change("\(pack.name) \(pack.version) applied.") {
            try PackStore.shared.install(pack, check: Self.check)
            for mod in Mod.allCases where pack.files[mod.fileName] != nil && mod != .mewMew { ModLibrary.enable(mod) }
        }
    }

    func undo() { change("The last change was undone.") { try PackStore.shared.undo() } }
    func removeAll() { change("Removed. The app uses its own again.") { try PackStore.shared.removeAll() } }

    private func change(_ done: String, _ body: () throws -> Void) {
        do {
            guard !bs_is_running(), !GameLibrary.shared.isImporting, LookMaker.shared.progress == nil else { throw ShellError("Quit the game first.") }
            try body()
            Updater.shared.message = done
        } catch {
            Updater.shared.message = "Nothing was changed: \(importFailureReason(error))"
        }
        applied = PackStore.shared.applied
        canUndo = PackStore.shared.canUndo
        PackStore.reload()
        AwardCenter.shared.reload()
        Art.reload()
        LookMaker.shared.redraw()
    }

    private static func check(_ file: URL) throws {
        let name = file.lastPathComponent
        if let mod = Mod.allCases.first(where: { $0.fileName == name }) {
            _ = try ModLibrary.check(mod, file)
        } else if name == UpdatePack.marks {
            guard bs_probe_marks(file.path) > 0 else { throw ShellError("\(name) is damaged.") }
        } else if name == Award.file {
            for award in try Award.read(Data(contentsOf: file)) {
                guard award.when.map({ bs_check_award($0) }) ?? true else { throw ShellError("\(award.id) in \(name) is damaged.") }
            }
        } else if file.pathExtension == "png" {
            guard let image = UIImage(contentsOfFile: file.path)?.cgImage, max(image.width, image.height) <= 4096
            else { throw ShellError("\(name) is not a usable picture.") }
        }
    }

    func question(_ pack: UpdatePack) -> String {
        let now = applied.first { $0.name == pack.name }.map { " You have \($0.version)." } ?? ""
        return "Apply \(pack.name) \(pack.version)?\(now)" + (pack.notes.map { "\n\($0)" } ?? "") + "\nSaves and games are not changed."
    }
}

/// In Settings.
struct PackBox: View {
    @ObservedObject private var packs = UpdatePacks.shared
    @State private var picking = false

    var body: some View {
        PixelBox(header: "Update files", footer: bs_is_running() ? "Quit the game to change this."
                 : "A .utpack file changes pictures, colours, damage marks and mods without a new install.") {
            ForEach(packs.applied, id: \.name) { Text("\($0.name) \($0.version)").font(Theme.font(.body)) }
            PixelButton(title: "Open an update file") { picking = true }
            if packs.canUndo { PixelButton(title: "Undo the last change") { packs.undo() } }
            if !packs.applied.isEmpty { PixelButton(title: "Remove all update files") { packs.removeAll() } }
        }
        .disabled(bs_is_running())
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { packs.open(url) }
        }
    }
}
