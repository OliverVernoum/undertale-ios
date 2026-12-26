import SwiftUI
import UIKit

/// Small pictures for the achievements, the wardrobe and the app's icon, cut from the player's own games once for each of their files.
@MainActor
final class Pictures: ObservableObject {
    static let shared = Pictures()
    private static let folder = URL.applicationSupportDirectory.appendingPathComponent("Pictures", isDirectory: true)
    private static let madeKey = "pictures.madeFrom"
    private static var cache: [String: UIImage] = [:]

    /// Changes when there are new ones.
    @Published private(set) var version = 0
    private var isWorking = false

    static func image(_ name: String) -> UIImage? {
        if let known = cache[name] { return known }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "hosts"), name.contains("flowerytree") { // as large as the real one, to be in the way like it
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: 320, height: 320), format: format).image { _ in }
        }
        if UserDefaults.standard.bool(forKey: "hosts") { return Art.image(Art.heart) } // for the photographs, which have no game
        #endif
        for folder in [folder, GameLibrary.bundledFolder.appendingPathComponent("icons")] {
            guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(name + ".png").path) else { continue }
            cache[name] = image
            return image
        }
        return nil
    }

    /// `chapter`: 0 = UNDERTALE.
    private static func dataWin(_ chapter: String) -> URL {
        chapter == "0" ? GameLibrary.dataWin
            : GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent().appendingPathComponent("chapter\(chapter)_windows/data.win")
    }

    /// Icons that only an update knows, before it is packed.
    static func make(icons: [String: String]) async {
        let missing = icons.filter { image("icon_" + $0.key) == nil }
        guard !missing.isEmpty, !bs_is_running() else { return }
        let work = Dictionary(grouping: missing, by: { String($0.value.prefix(1)) }).map { chapter, items in
            (file: dataWin(chapter).path, list: items.map { "icon_\($0.key)\($0.value.dropFirst())" }.joined(separator: "\n"))
        }
        let folder = folder
        await Task.detached {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for part in work { bs_make_icons(part.list, part.file, folder.path) }
        }.value
    }

    func makeIfNeeded() {
        guard !isWorking, !bs_is_running(), !GameLibrary.shared.isImporting else { return }
        var wanted: [(String, String)] = []
        for award in AwardCenter.shared.all { if let icon = award.icon { wanted.append((award.id, icon)) } }
        for item in Cosmetic.of(.icon) where !item.value.isEmpty { wanted.append(("icon_" + item.id, item.value)) }
        for walker in Walker.all { for frame in 0..<walker.frames { wanted.append(("walk_\(walker.id)_\(frame)", "\(walker.sprite) \(frame)")) } }
        for face in Host.faces { wanted.append((face.name, face.sprite)) }
        var made = UserDefaults.standard.dictionary(forKey: Self.madeKey) as? [String: String] ?? [:]
        var work: [(chapter: String, file: String, list: String)] = []
        for (chapter, items) in Dictionary(grouping: wanted, by: { String($0.1.prefix { $0 != " " }) }) {
            let file = Self.dataWin(chapter)
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { continue }
            let list = items.map { $0.0 + $0.1.dropFirst(chapter.count) }.sorted().joined(separator: "\n"), mark = "2 \(size) \(IpaIcon.crc(Data(list.utf8)))"
            guard made[chapter] != mark else { continue }
            made[chapter] = mark // also when some are missing: not at every start
            work.append((chapter, file.path, list))
        }
        guard !work.isEmpty else { return }
        isWorking = true
        let folder = Self.folder
        Task {
            await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for part in work { bs_make_icons(part.list, part.file, folder.path) }
            }.value
            UserDefaults.standard.set(made, forKey: Self.madeKey)
            Self.cache = [:]
            isWorking = false
            version += 1
        }
    }
}

/// The icon on the home screen. iOS only takes one that came with the installation, see IpaIcon.
@MainActor
enum AppIcon {
    static let inside: Set<String> = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        return Set((icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]).keys)
    }()

    /// The version before packs an update, and does not know the icons that are new in it.
    static func isMissing(_ item: Cosmetic) -> Bool {
        item.kind == .icon && !item.value.isEmpty && !inside.contains(item.id) && Pictures.image("icon_" + item.id) != nil
    }

    static var someMissing: Bool { inside.isEmpty || Cosmetic.of(.icon).contains(where: isMissing) }

    /// Once, for an app that came without icons: nobody would look for them.
    static func offerOnce() {
        #if !DEBUG
        guard Art.fromGame, inside.isEmpty, UIApplication.shared.supportsAlternateIcons, !UserDefaults.standard.bool(forKey: "icon.asked") else { return }
        UserDefaults.standard.set(true, forKey: "icon.asked")
        Updater.shared.offeringIcons = true
        #endif
    }

    /// Also at the start: an update may have put the first one back.
    static func apply() {
        let id = Cosmetic.chosen(.icon).id, name = id == "heart" ? nil : id
        guard UIApplication.shared.supportsAlternateIcons, UIApplication.shared.alternateIconName != name, name.map(inside.contains) ?? true else { return }
        UIApplication.shared.setAlternateIconName(name) { error in
            if let error { Task { @MainActor in Updater.shared.message = "iOS did not take the icon: \(error.localizedDescription)" } }
        }
    }
}
