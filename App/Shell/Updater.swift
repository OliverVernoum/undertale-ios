import SwiftUI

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

    func checkAtStart() {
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

    /// For any other sideloading tool.
    func download() {
        if let url = available?.downloadURL { UIApplication.shared.open(url) }
    }

    var choices: [DialogChoice] {
        [DialogChoice("Update with SideStore") { self.install(with: "SideStore", scheme: "sidestore") },
         DialogChoice("Update with AltStore") { self.install(with: "AltStore", scheme: "altstore") },
         DialogChoice("Download the file") { self.download() },
         DialogChoice("Later") { self.skip() }]
    }

    var offer: String {
        guard let available else { return "" }
        return "Version \(available.version) is out." + (available.localizedDescription.map { "\n\($0)" } ?? "")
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
