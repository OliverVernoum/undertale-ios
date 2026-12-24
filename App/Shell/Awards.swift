import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// An achievement, from App/Assets/awards.json or an update file. Has one of `when`, `dojo`, `wins`, `daily` and `secret`.
struct Award: Decodable, Equatable {
    let id: String
    let game: Game
    let title: String
    let text: String
    /// What the engine watches for, see extras_awards.c.
    var when: String?
    /// A fight or ready-made rush of the dojo that has to be won, by name.
    var dojo: String?
    var noHit: Bool?
    /// How many different fights and rushes of the dojo have to be won.
    var wins: Int?
    /// How many daily challenges of its game have to be won.
    var daily: Int?
    /// Found in the app itself.
    var secret: Bool?
    /// Its picture: the chapter of DELTARUNE it is in, 0 for UNDERTALE, a sprite and a frame. The player's own game has it.
    var icon: String?
    /// Its text would give something away.
    var hidden: Bool?

    static let file = "awards.json"

    static func read(_ data: Data) throws -> [Award] {
        guard let awards = try? JSONDecoder().decode([Award].self, from: data), Set(awards.map(\.id)).count == awards.count,
              awards.allSatisfy(\.isUsable) else { throw ShellError("\(file) is damaged.") }
        return awards
    }

    private var isUsable: Bool {
        id.range(of: "^[a-z0-9_]{1,60}$", options: .regularExpression) != nil && !title.isEmpty
            && [when != nil, dojo != nil, wins != nil, daily != nil, secret == true].filter { $0 }.count == 1 && when?.contains(where: \.isWhitespace) != true
    }

    /// Later lists replace achievements of the same id and add the others.
    static func merge(_ lists: [[Award]]) -> [Award] {
        lists.joined().reduce(into: []) { all, award in
            if let old = all.firstIndex(where: { $0.id == award.id }) { all[old] = award } else { all.append(award) }
        }
    }

    /// From the records of the dojo, whose keys are "undertale|Snowdin: Papyrus|LV 1" and "undertale|Main boss rush|LV 1|heal".
    func isEarned(by records: [String: DojoRecord], challenges: Int = 0) -> Bool {
        if let daily { return challenges >= daily }
        let won = records.filter { $0.key.hasPrefix(game.rawValue + "|") && $0.value.wins > 0 }.map { key, record -> (name: String, noHit: Bool) in
            let name = key.split(separator: "|").dropFirst().first.map(String.init) ?? ""
            return (name, record.noHit)
        }
        if let wins { return Set(won.map(\.name)).count >= wins }
        guard let dojo else { return false }
        return won.contains { ($0.name == dojo || $0.name.hasSuffix(": " + dojo)) && ($0.noHit || noHit != true) }
    }
}

/// Which ones the player has, and since when.
enum AwardBook {
    private static let key = "awards.unlocked"

    static func unlocked(in defaults: UserDefaults = .standard) -> [String: Date] {
        defaults.dictionary(forKey: key) as? [String: Date] ?? [:]
    }

    /// Returns those that are new.
    static func unlock(_ awards: [Award], in defaults: UserDefaults = .standard, now: Date = Date()) -> [Award] {
        var known = unlocked(in: defaults)
        let new = awards.filter { known[$0.id] == nil }
        guard !new.isEmpty else { return [] }
        for award in new { known[award.id] = now }
        defaults.set(known, forKey: key)
        return new
    }
}
