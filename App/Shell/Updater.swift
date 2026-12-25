import SwiftUI
import UIKit

/// iOS lets no app replace itself, so this finds a new version and hands it to the sideloading app that installed this one.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let atStart = "updates.atStart"
    private static let skipped = "updates.skipped"
    static let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) ?? 0
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    private static let source = (Bundle.main.object(forInfoDictionaryKey: "UpdateURL") as? String).flatMap(URL.init(string:))

    @Published private(set) var available: UpdateInfo?
    @Published private(set) var isChecking = false
    /// The update is offered on the start screens until it is taken or put off.
    @Published var offering = false
    @Published var message: String?
    @Published var offeringIcons = false

    func checkAtStart() {
        // An update with the player's icons, handed over the last time
        let temporary = FileManager.default.temporaryDirectory
        for file in (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "ipa" {
            try? FileManager.default.removeItem(at: file)
        }
        #if !DEBUG
        guard UserDefaults.standard.object(forKey: Self.atStart) as? Bool ?? true else { return }
        check(quietly: true)
        #endif
    }

    func check(quietly: Bool = false) {
        guard !isChecking, let source = Self.source else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                let request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ShellError("The update server did not answer.") }
                available = try UpdateInfo.newer(than: Self.build, in: data)
                if let available {
                    offering = !quietly || UserDefaults.standard.string(forKey: Self.skipped) != available.buildVersion
                } else if !quietly {
                    message = "You have the newest version."
                }
            } catch {
                if !quietly { message = "Could not look for updates: \(error.localizedDescription)" }
            }
        }
    }

    func skip() { UserDefaults.standard.set(available?.buildVersion, forKey: Self.skipped) }

    func install(with name: String, scheme: String) {
        guard let link = available?.installLink(for: scheme) else { return }
        UIApplication.shared.open(link) { opened in
            if !opened { self.message = "\(name) is not on this device." }
        }
    }

    /// The heart of the player's own game and the icons of the wardrobe, drawn as tools/game_icon.py does. Nil without a game.
    static func gameIcons(and others: some Sequence<String> = []) -> [String: Data]? {
        guard let heart = Art.file("game_cursor_heart.png").flatMap({ UIImage(contentsOfFile: $0.path) }) else { return nil }
        var icons = drawIcon("GameIcon", heart, part: 0.7)
        for id in Set(Cosmetic.of(.icon).map(\.id)).union(others) {
            if let picture = Pictures.image("icon_" + id) { icons.merge(drawIcon("Icon-" + id, picture, part: 0.8)) { $1 } }
        }
        return icons
    }

    /// The update with these icons, and with those that are new in it.
    static func pack(_ ipa: Data) async throws -> Data {
        let wanted = try await Task.detached { try IpaIcon.wanted(by: ipa) }.value
        await Pictures.make(icons: wanted)
        guard let icons = gameIcons(and: wanted.keys) else { return ipa }
        return try await Task.detached { try IpaIcon.add(icons, to: ipa) }.value
    }

    private static func drawIcon(_ name: String, _ picture: UIImage, part: CGFloat) -> [String: Data] {
        let sizes = ["60x60@2x.png": 120, "60x60@3x.png": 180, "76x76@2x~ipad.png": 152] as [String: CGFloat]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return Dictionary(uniqueKeysWithValues: sizes.map { end, size in
            let width = picture.size.width * picture.scale, whole = (size * part / width).rounded(.down)
            let side = whole >= 1 ? whole * width : size * part // whole pixels stay square
            return (name + end, UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).pngData { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: size, height: size))
                context.cgContext.interpolationQuality = .none
                picture.draw(in: CGRect(x: ((size - side) / 2).rounded(), y: ((size - side) / 2).rounded(), width: side, height: side))
            })
        })
    }

    /// The version that is out, also when this is it, with the player's icons: for an app that was installed without them.
    func putIconsIn() {
        guard !isChecking, let source = Self.source, Art.fromGame else { return }
        isChecking = true
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(for: URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
                available = try UpdateInfo.newer(than: 0, in: data)
                isChecking = false
                installWithGameIcon()
            } catch {
                isChecking = false
                message = "Could not get the app: \(error.localizedDescription)"
            }
        }
    }

    /// Fetches the update, gives it the game's own heart as its icon, and lets the player hand it to AltStore or SideStore.
    func installWithGameIcon() {
        guard let available, !isChecking else { return }
        isChecking = true
        message = "Getting the update. Then choose AltStore or SideStore in the list."
        Task {
            defer { isChecking = false }
            do {
                let (data, response) = try await URLSession.shared.data(from: available.downloadURL)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ShellError("The update server did not answer.") }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("Undertale-\(available.version).ipa")
                try await Self.pack(data).write(to: file)
                message = nil
                share(file)
            } catch {
                message = "Could not get the update: \(error.localizedDescription)"
            }
        }
    }

    private func share(_ file: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(sheet, animated: true)
    }

    /// For any other sideloading tool.
    func download() {
        if let url = available?.downloadURL { UIApplication.shared.open(url) }
    }

    var choices: [DialogChoice] {
        // The direct ways are also the way out should the list not show the other app.
        (Art.fromGame ? [DialogChoice("Update, keep my icon") { self.installWithGameIcon() }] : []) +
        [DialogChoice("SideStore, plain icon") { self.install(with: "SideStore", scheme: "sidestore") },
         DialogChoice("AltStore, plain icon") { self.install(with: "AltStore", scheme: "altstore") },
         DialogChoice("Download the file") { self.download() },
         DialogChoice("Later") { self.skip() }]
    }

    var offer: String {
        guard let available else { return "" }
        return "Version \(available.version) is out." + (available.localizedDescription.map { "\n\($0)" } ?? "")
            + (!Art.fromGame ? "" : "\nThe game's heart and your other icons come from your own files. The first choice puts them into the update; the others are quicker, but the icon turns plain.")
            + "\nInstall it over this one. Do not delete the app: that deletes your saves and games."
    }
}

private struct UpdateDialogs: ViewModifier {
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var packs = UpdatePacks.shared
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .pixelDialog(isPresented: Binding(get: { isActive && packs.pending != nil }, set: { if !$0 { packs.pending = nil } }),
                         message: packs.pending.map(packs.question) ?? "", choices: packs.pending.map { pack in
                             [DialogChoice("Apply") { packs.apply(pack) }, DialogChoice("Cancel")]
                         } ?? [])
            .pixelDialog(isPresented: Binding(get: { isActive && packs.pending == nil && updater.offering }, set: { if !$0 { updater.offering = false } }),
                         message: updater.offer, choices: updater.choices)
            .pixelDialog(isPresented: Binding(get: { isActive && packs.pending == nil && !updater.offering && updater.message != nil },
                                              set: { if !$0 { updater.message = nil } }),
                         message: updater.message ?? "", choices: [DialogChoice("OK")])
            .pixelDialog(isPresented: Binding(get: { isActive && packs.pending == nil && !updater.offering && updater.message == nil && updater.offeringIcons },
                                              set: { if !$0 { updater.offeringIcons = false } }),
                         message: (AppIcon.inside.isEmpty ? "Give the app the heart from your own game as its icon?" : "This icon is newer than your installation. Put it in?") + "\nThis gets the app once more with your icons in it. Choose AltStore or SideStore in the list and install it over this one: saves and games stay. After that you can change the icon in the Wardrobe.",
                         choices: [DialogChoice("Put my icons in") { updater.putIconsIn() }, DialogChoice("Not now, it is in the Wardrobe")])
    }
}

extension View {
    func updateDialogs(isActive: Bool = true) -> some View { modifier(UpdateDialogs(isActive: isActive)) }
}

/// In Settings.
struct UpdateBox: View {
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Updater.atStart) private var atStart = true

    var body: some View {
        PixelBox(header: "Updates", footer: "This is version \(Updater.version). SideStore or AltStore installs the new one over it. Saves and imported games stay.") {
            PixelButton(title: updater.isChecking ? "Looking…" : "Look for an update") { updater.check() }
                .disabled(updater.isChecking)
            PixelToggle(title: "Look when the app starts", isOn: $atStart)
        }
    }
}
