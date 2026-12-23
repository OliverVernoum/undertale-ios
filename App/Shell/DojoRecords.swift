import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// How a dojo fight or rush went.
struct DojoResult {
    let won: Int
    let of: Int
    /// Game time, so neither slow motion nor fast-forward changes it.
    let seconds: Double
    let hits: Int
    var complete: Bool { of > 0 && won == of }
}

struct DojoRecord: Codable, Equatable {
    var best: Double?
    var noHit = false
    var streak = 0
    var longest = 0
    var wins = 0

    static func time(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }

    /// Nil before the first win.
    var summary: String? {
        guard let best else { return nil }
        return ([Self.time(best), noHit ? "no hits" : nil, streak > 1 ? "streak \(streak)" : nil,
                 longest > max(streak, 1) ? "longest \(longest)" : nil] as [String?]).compactMap { $0 }.joined(separator: ", ")
    }
}

/// Kept for every fight and ready-made rush by itself. Practice runs and hand-picked mixes are not recorded.
enum DojoRecords {
    private static let key = "dojo.records"

    static func all(in defaults: UserDefaults = .standard) -> [String: DojoRecord] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: DojoRecord].self, from: $0) } ?? [:]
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
                record.best = min(record.best ?? .infinity, result.seconds)
                record.noHit = record.noHit || result.hits == 0
                record.wins += 1
                record.streak += 1
                record.longest = max(record.longest, record.streak)
                if record.streak > 1 { lines.append("\(record.streak) wins in a row") }
            } else {
                record.streak = 0
            }
            records[title] = record
            if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: key) }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
