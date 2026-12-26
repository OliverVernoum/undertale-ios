import Foundation

// Foundation only: the unit tests compile this file without the app or the engine. Android/…/Challenge.java does the same sums.

/// Rules that make dojo battles harder.
struct DojoRules: Equatable {
    /// So many hits and it is over; 0 = as many as the HP takes.
    var hits = 0
    var noItems = false
    var fast = false

    static let speed = 1.5
}

/// One battle for each day and game, the same on every device.
struct Challenge: Equatable {
    let day: Int
    /// Its place in the list of bosses.
    let boss: Int
    /// UNDERTALE only.
    let level: Int
    let rules: DojoRules

    var text: String {
        rules.hits > 0 ? "Three hits end it" : rules.noItems ? "No items" : "1.5x speed"
    }

    /// In the player's time zone. Not `Calendar.current`: a Japanese or Buddhist one counts other years.
    private static var gregorian: Calendar { Calendar(identifier: .gregorian) }

    /// Days since 1970 by the player's own clock.
    static func day(of date: Date = Date(), in calendar: Calendar = gregorian) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        return Int((utc.date(from: parts) ?? date).timeIntervalSince1970 / 86400)
    }

    static func of(day: Int, game: Game, bosses: Int) -> Challenge? {
        guard bosses > 0 else { return nil }
        func mix(_ x: UInt32) -> UInt32 {
            let y = (x >> 16 ^ x) &* 0x45d9f3b, z = (y >> 16 ^ y) &* 0x45d9f3b
            return z >> 16 ^ z
        }
        let a = mix(UInt32(truncatingIfNeeded: day * 2 + (game == .deltarune ? 1 : 0))), b = mix(a &+ 1), c = mix(b &+ 1)
        let rules = [DojoRules(hits: 3), DojoRules(noItems: true), DojoRules(fast: true)][Int(b % 3)]
        return Challenge(day: day, boss: Int(a % UInt32(bosses)), level: [3, 7, 11, 15, 19][Int(c % 5)], rules: rules)
    }
}

/// The days that were won.
struct ChallengeLog: Codable, Equatable {
    var last = 0
    var streak = 0
    var total = 0

    private static func key(_ game: Game) -> String { "challenge." + game.rawValue }

    static func load(_ game: Game, in defaults: UserDefaults = .standard) -> ChallengeLog {
        defaults.data(forKey: key(game)).flatMap { try? JSONDecoder().decode(ChallengeLog.self, from: $0) } ?? ChallengeLog()
    }

    /// Once for each day.
    static func win(_ day: Int, game: Game, in defaults: UserDefaults = .standard) {
        var log = load(game, in: defaults)
        guard day > log.last else { return }
        log = ChallengeLog(last: day, streak: log.last == day - 1 ? log.streak + 1 : 1, total: log.total + 1)
        if let data = try? JSONEncoder().encode(log) { defaults.set(data, forKey: key(game)) }
    }

    func summary(today: Int) -> String {
        let now = last >= today - 1 ? streak : 0
        return (last == today ? "Done today. " : "") + "\(total) won" + (now > 1 ? ", \(now) days in a row" : "")
    }
}

/// Numbers that somebody picks up, from App/Assets/phone.json.
struct PhoneCall: Decodable, Equatable {
    let text: String
    /// Of both, the first one the player's games have. "1 snd_bell": the chapter of DELTARUNE, 0 for UNDERTALE. "mus/man.ogg" is DELTARUNE's.
    var sounds: [String] = []
    var songs: [String] = []

    static let nobody = PhoneCall(text: "* It rings for a long time.\n* Nobody picks up.", sounds: ["0 snd_phone"])
}

enum Phone {
    static let numbers: [String: PhoneCall] = Bundle.main.url(forResource: "phone", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: PhoneCall].self, from: $0) } ?? [:]
    private static let key = "phone.answered"

    /// What is heard, and whether that makes three that answered.
    static func call(_ number: String, in defaults: UserDefaults = .standard, numbers: [String: PhoneCall] = numbers) -> (call: PhoneCall, three: Bool) {
        guard let call = numbers[number] else { return (.nobody, false) }
        let known = Set(defaults.stringArray(forKey: key) ?? []).union([number])
        defaults.set(known.sorted(), forKey: key)
        return (call, known.count >= 3)
    }
}
