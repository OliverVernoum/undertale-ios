import SwiftUI

/// What a long press on the app's icon offers: each game, with where the player is.
@MainActor
final class QuickStart: ObservableObject {
    static let shared = QuickStart()
    @Published var wanted: Game?

    static func offer(_ model: AppModel) {
        UIApplication.shared.shortcutItems = Game.allCases.filter(GameLibrary.shared.has).map { game in
            let place = model.save(of: game).map { [$0.whereabouts, "LV \($0.level)"].filter { !$0.isEmpty }.joined(separator: ", ") }
            return UIApplicationShortcutItem(type: game.rawValue, localizedTitle: game.name, localizedSubtitle: place, icon: .init(systemImageName: "heart.fill"))
        }
    }

    // SwiftUI has no way of its own to hear of these.
    final class Delegate: NSObject, UIApplicationDelegate {
        func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
            if let item = options.shortcutItem { QuickStart.shared.wanted = Game(rawValue: item.type) }
            let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
            configuration.delegateClass = Scene.self
            return configuration
        }
    }

    final class Scene: NSObject, UIWindowSceneDelegate {
        func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
            QuickStart.shared.wanted = Game(rawValue: item.type)
            completionHandler(true)
        }
    }
}
