import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// How a dojo fight or rush went.
struct DojoResult {
    let won: Int
    let of: Int
    /// Game time, so neither slow motion nor fast-forward changes it.
    let seconds: Double
    let hits: Int
    /// When each fight of a rush was won.
    var splits: [Double] = []
    var complete: Bool { of > 0 && won == of }
}

struct DojoRecord: Codable, Equatable {
    var best: Double?
    var noHit = false
    var streak = 0
    var longest = 0
    var wins = 0
    /// Of the best run of a rush; none from before version 0.80.
    var splits: [Double]?
    /// Lost since the last win.
    var tries: Int?

    static func time(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }

    /// Nil before the first win.
    var summary: String? {
        let tries = tries.flatMap { $0 > 0 ? "\($0) \($0 == 1 ? "try" : "tries")" : nil }
        guard let best else { return tries }
        return ([Self.time(best), noHit ? "no hits" : nil, streak > 1 ? "streak \(streak)" : nil,
                 longest > max(streak, 1) ? "longest \(longest)" : nil, tries.map { $0 + " since" }] as [String?]).compactMap { $0 }.joined(separator: ", ")
    }
}

/// The numbers on the page of the achievements.
enum Stats {
    static func played(_ seconds: Double, game: String, today: Int, in defaults: UserDefaults = .standard) {
        defaults.set(defaults.double(forKey: "stats.time." + game) + seconds, forKey: "stats.time." + game)
        guard defaults.integer(forKey: "stats.day." + game) != today else { return }
        defaults.set(defaults.integer(forKey: "stats.day." + game) == today - 1 ? defaults.integer(forKey: "stats.row." + game) + 1 : 1, forKey: "stats.row." + game)
        defaults.set(today, forKey: "stats.day." + game)
        defaults.set(defaults.integer(forKey: "stats.days." + game) + 1, forKey: "stats.days." + game)
    }

    static func lines(game: String, in defaults: UserDefaults = .standard) -> [(name: String, value: String)] {
        let records = DojoRecords.all(in: defaults).filter { $0.key.hasPrefix(game + "|") }.map(\.value)
        let minutes = Int(defaults.double(forKey: "stats.time." + game)) / 60
        return [("Time played", "\(minutes / 60) h \(minutes % 60) min"), ("Days played", "\(defaults.integer(forKey: "stats.days." + game))"),
                ("Dojo wins", "\(records.map(\.wins).reduce(0, +))"), ("Won without a hit", "\(records.filter(\.noHit).count)"),
                ("Longest streak", "\(records.map(\.longest).max() ?? 0)")]
    }
}

/// Kept for every fight and ready-made rush by itself. Practice runs and hand-picked mixes are not recorded.
enum DojoRecords {
    private static let key = "dojo.records"
    static let showSplits = "dojo.splits"

    /// The time now, and how far from the best run: "1:12.4 (-3.2)".
    static func split(_ splits: [Double], best: [Double]?) -> String {
        guard let now = splits.last else { return "" }
        guard let best, best.count >= splits.count else { return DojoRecord.time(now) }
        return DojoRecord.time(now) + String(format: " (%+.1f)", now - best[splits.count - 1])
    }

    static func all(in defaults: UserDefaults = .standard) -> [String: DojoRecord] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: DojoRecord].self, from: $0) } ?? [:]
    }

    /// Again and again in another order. No boss comes twice in a row.
    static func endlessOrder(_ bosses: [Int32], count: Int) -> [Int32] {
        var all: [Int32] = []
        while all.count < count, bosses.count > 1 {
            let next = bosses.shuffled()
            all += next.first == all.last ? next.reversed() : next
        }
        return Array(all.prefix(count))
    }

    /// What to tell the player after it.
    static func endless(won: Int, key: String, practice: Bool, in defaults: UserDefaults = .standard) -> String {
        let text = won == 1 ? "1 fight won before the end." : "\(won) fights won before the end.", best = defaults.integer(forKey: key)
        if practice { return text + "\nPractice is not recorded." }
        if won > best { defaults.set(won, forKey: key) }
        return text + (won > best ? best > 0 ? "\nNew best! Before: \(best)" : "\nThat is one to beat." : best > 0 ? "\nBest: \(best)" : "")
    }

    /// `title` is nil for what is not recorded. Returns what to tell the player, nil if there is nothing to say.
    static func finish(_ result: DojoResult, title: String?, practice: Bool, in defaults: UserDefaults = .standard) -> String? {
        var lines: [String] = []
        if result.complete {
            lines = [result.of == 1 ? "You won!" : "You won all \(result.of) fights!", "Time \(DojoRecord.time(result.seconds))"]
            if result.hits == 0, !practice { lines.append("No hits taken!") }
        } else if result.of > 1 {
            lines = ["You won \(result.won) of \(result.of) fights."]
        }
        if practice {
            if result.complete { lines.append("Practice is not recorded.") }
        } else if let title {
            var records = all(in: defaults)
            var record = records[title] ?? DojoRecord()
            if result.complete {
                if let best = record.best {
                    lines.append(result.seconds < best ? "New best! Before: \(DojoRecord.time(best))" : "Best: \(DojoRecord.time(best))")
                }
                if result.of > 1, result.seconds < record.best ?? .infinity { record.splits = result.splits.isEmpty ? nil : result.splits }
                record.best = min(record.best ?? .infinity, result.seconds)
                record.noHit = record.noHit || result.hits == 0
                record.wins += 1
                if let tries = record.tries, tries > 0 { lines.append("It took \(tries + 1) tries") }
                record.tries = nil
                record.streak += 1
                record.longest = max(record.longest, record.streak)
                if record.streak > 1 { lines.append("\(record.streak) wins in a row") }
            } else {
                record.streak = 0
                record.tries = (record.tries ?? 0) + 1
            }
            records[title] = record
            if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: key) }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
