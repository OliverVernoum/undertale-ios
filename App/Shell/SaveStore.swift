import SwiftUI
import UniformTypeIdentifiers

enum SaveStore {
    /// Visible in the Files app.
    static var savesFolder: URL { URL.documentsDirectory.appendingPathComponent("Saves", isDirectory: true) }
    static var backupsFolder: URL { URL.documentsDirectory.appendingPathComponent("Save Backups", isDirectory: true) }

    static func prepare() throws {
        try FileManager.default.createDirectory(at: savesFolder, withIntermediateDirectories: true)
    }

    static func saveFiles() -> [URL] {
        ((try? folderFiles(savesFolder)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Newest first.
    static func backups() -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: backupsFolder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private static func backUpCurrent() throws {
        guard !saveFiles().isEmpty else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        try FileManager.default.createDirectory(at: backupsFolder, withIntermediateDirectories: true)
        // copyItem refuses to overwrite, so an earlier backup can never be lost.
        try FileManager.default.copyItem(at: savesFolder,
                                         to: backupsFolder.appendingPathComponent(formatter.string(from: Date())))
    }

    private static let gameAssetExtensions: Set<String> = ["win", "ios", "unx", "ogg", "exe", "dll", "png"]

    private static func isKnownSave(_ name: String) -> Bool {
        ["file0", "file8", "file9", "undertale.ini", "config.ini"].contains(name)
            || name.hasPrefix("system_information_")
    }

    /// Merges the picked files (or the files in picked folders) into the saves, after a backup.
    /// The caller must make sure the game is not running.
    static func importSaves(from urls: [URL]) throws -> Int {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        try prepare()
        let staged = try makeStagingFolder(for: savesFolder)
        defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
        for file in saveFiles() {
            try fm.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent))
        }

        var imported: [String] = []
        func take(_ source: URL) throws {
            // PC file names are case-insensitive; the game asks for lower case.
            let name = source.lastPathComponent.lowercased()
            guard !gameAssetExtensions.contains(source.pathExtension.lowercased()) else { return }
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
        guard imported.contains(where: isKnownSave) else {
            throw ShellError("No Undertale save files found (file0, undertale.ini, …). Nothing was changed.")
        }
        try backUpCurrent()
        try installFolder(staged, at: savesFolder)
        return imported.count
    }

    /// Makes the saves exactly match the backup, after backing up what is there now.
    static func restore(_ backup: URL) throws {
        let fm = FileManager.default
        let staged = try makeStagingFolder(for: savesFolder)
        defer { try? fm.removeItem(at: staged.deletingLastPathComponent()) }
        for file in try folderFiles(backup) {
            try fm.copyItem(at: file, to: staged.appendingPathComponent(file.lastPathComponent))
        }
        try backUpCurrent()
        try installFolder(staged, at: savesFolder)
    }
}

struct SavesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var backups: [URL] = []
    @State private var picking = false
    @State private var busy = false
    @State private var restoreCandidate: URL?
    @State private var message: String?

    var body: some View {
        PixelScreen(title: "SAVES", backTitle: "Done", back: { if !busy { dismiss() } }, scene: .ruins) {
            PixelBox(footer: "Pick the save files, or the folder holding them (on Windows: %LOCALAPPDATA%\\UNDERTALE). Files with the same name are replaced, after your current saves are backed up.") {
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
            PixelBox(header: "Current saves") {
                if files.isEmpty { Text("None yet").font(Theme.font(.body)).foregroundStyle(Color(Theme.grey)) }
                ForEach(files, id: \.self) { Text($0.lastPathComponent).font(Theme.font(.body)) }
            }
            PixelBox(header: "Backups (choose to restore)") {
                if backups.isEmpty { Text("None yet").font(Theme.font(.body)).foregroundStyle(Color(Theme.grey)) }
                ForEach(backups, id: \.self) { backup in
                    PixelButton(title: backup.lastPathComponent, boxed: false,
                                spoken: "Restore backup \(backup.lastPathComponent)") {
                        restoreCandidate = backup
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
                run {
                    let count = try SaveStore.importSaves(from: urls)
                    return "Imported \(count) file(s)."
                }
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
        return [DialogChoice("Restore") {
            guard let backup else { return }
            run {
                try SaveStore.restore(backup)
                return "Backup restored."
            }
        }, DialogChoice("Cancel")]
    }

    private func reload() {
        files = SaveStore.saveFiles()
        backups = SaveStore.backups()
    }

    private func run(_ work: @escaping @Sendable () throws -> String) {
        guard !busy, !bs_is_running() else { return }
        busy = true
        Task { @MainActor in
            do {
                message = try await Task.detached(priority: .userInitiated, operation: work).value
            } catch {
                message = error.localizedDescription
            }
            reload()
            busy = false
        }
    }
}
