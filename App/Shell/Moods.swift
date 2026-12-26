import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// What the menus say about what the player did, from App/Assets/moods.json: the first line whose conditions are all true
/// and that has rested long enough. After those come the ordinary lines.
struct Mood: Decodable {
    /// "home", or somebody in hosts.json.
    let page: String
    /// From and to, of what is in `state`. What the state does not have is not true.
    let when: [String: [Int]]
    let text: String
    /// Days before it is said again.
    let rest: Int

    static let all: [Mood] = Bundle.main.url(forResource: "moods", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Mood].self, from: $0) } ?? []
    private static let key = "moods.said"

    static func say(_ page: String, _ state: [String: Int], today: Int, of moods: [Mood] = all, in defaults: UserDefaults = .standard) -> String? {
        var said = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        guard let mood = moods.first(where: { mood in
            mood.page == page && today - (said[mood.text] ?? -1000) >= mood.rest
                && mood.when.allSatisfy { name, range in state[name].map { range.count == 2 && range[0] <= $0 && $0 <= range[1] } ?? false }
        }) else { return nil }
        said[mood.text] = today
        defaults.set(said, forKey: key)
        return mood.text
    }
}
