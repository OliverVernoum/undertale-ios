import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// What a save file says about itself. Only reads. Text files, one value on each line, in the order the games write them.
struct SaveSummary: Equatable {
    var title: String
    var name: String
    var level: Int
    var place: String?
    var seconds: Int
    var route: String?
    /// When the file was written.
    var date: Date? = nil

    var time: String {
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        return hours > 0 ? "\(hours) h \(minutes) min" : "\(minutes) min"
    }

    /// As the games' own save box has it.
    var clock: String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    var detail: String {
        (["LV \(level)", time, place, route].compactMap { $0 }).joined(separator: ", ")
    }

    /// The one that was played last, for the start screens.
    static func newest(of game: Game, in folder: URL) -> SaveSummary? {
        all(of: game, in: folder).filter { !$0.title.hasSuffix("finished") }.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    /// "Chapter 2, Cyber City", "Waterfall".
    var whereabouts: String { [title.hasPrefix("Chapter") ? String(title.prefix { $0 != "," }) : nil, place].compactMap { $0 }.joined(separator: ", ") }

    /// "Today 23:40", "Yesterday 23:40", "12 Dec 23:40".
    static func moment(_ date: Date, now: Date = Date(), in zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        let parts = calendar.dateComponents([.day, .month, .year, .hour, .minute], from: date)
        let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(parts.month ?? 1) - 1]
        let day = days == 0 ? "Today" : days == 1 ? "Yesterday" : "\(parts.day ?? 0) \(month)" + (parts.year == calendar.component(.year, from: now) ? "" : " \(parts.year ?? 0)")
        return day + String(format: " %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func all(of game: Game, in folder: URL) -> [SaveSummary] {
        func date(_ name: String) -> Date? { try? folder.appendingPathComponent(name).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        func text(_ name: String) -> String? {
            let url = folder.appendingPathComponent(name)
            // A save is about 20 kB; anything large is something else.
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1_000_000,
                  let data = try? Data(contentsOf: url) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        switch game {
        case .undertale:
            guard var save = text("file0").flatMap(undertale) else { return [] }
            save.date = date("file0")
            return [save]
        case .deltarune:
            let settings = text("dr.ini") ?? ""
            // 0...2 are the save slots; 3...5 keep the same slots as they were when the chapter was finished.
            return (1...7).flatMap { chapter in
                (0...5).compactMap { slot -> SaveSummary? in
                    let name = "filech\(chapter)_\(slot)"
                    guard var save = text(name).flatMap({ deltarune($0, chapter: chapter, slot: slot, settings: settings) }) else { return nil }
                    save.date = date(name)
                    return save
                }
            }
        }
    }

    private static func split(_ text: String) -> [Substring] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) // Windows' "\r\n" is one Character
    }

    /// Numbers come as "20", "20.00" or with a space behind them.
    private static func number(_ line: Substring) -> Int? {
        Double(line.trimmingCharacters(in: .whitespaces)).flatMap { abs($0) < 1e12 ? Int($0) : nil }
    }

    private static func area(of room: Int, in areas: [(ClosedRange<Int>, String)]) -> String? {
        areas.first { $0.0.contains(room) }?.1
    }

    // MARK: UNDERTALE

    static func undertale(_ text: String) -> SaveSummary? {
        let lines = split(text)
        // name, lv, ..., kills at 11, 8 pairs of item and phone, weapon, armour, 512 flags from 30, plot, 3 menu choices, song, room, time
        guard lines.count >= 549, let level = number(lines[1]), let kills = number(lines[11]),
              let room = number(lines[547]), let time = number(lines[548]) else { return nil }
        func flag(_ index: Int) -> Int { number(lines[30 + index]) ?? 0 }
        let place = area(of: room, in: undertaleAreas)
        // The game's own list of what a genocide run has done, in order; how far it must be in each area.
        let steps = [flag(202) >= 20, flag(45) == 4, flag(52) == 1, flag(53) == 1, flag(54) == 1, flag(57) == 2, flag(203) >= 16,
                     flag(67) == 1, flag(81) == 1, flag(252) == 1, flag(204) >= 18, flag(251) == 1 && flag(350) == 1, flag(402) == 1,
                     flag(397) == 1, flag(205) >= 40, flag(425) == 1]
        let done = flag(26) == 0 ? steps.prefix { $0 }.count : 0
        let needed = ["Ruins": 1, "Snowdin": 2, "Waterfall": 7, "Hotland": 12, "CORE": 12, "New Home": 16][place ?? ""] ?? 17
        let route = done >= needed ? "Genocide so far" : kills == 0 ? "No kills" : "\(kills) kill\(kills == 1 ? "" : "s")"
        return SaveSummary(title: "Save", name: String(lines[0]), level: level, place: place, seconds: time / 30, route: route)
    }

    /// Room numbers of version 1.08.
    private static let undertaleAreas: [(ClosedRange<Int>, String)] = [
        (4...43, "Ruins"), (44...81, "Snowdin"), (82...136, "Waterfall"), (137...187, "Hotland"), (188...212, "CORE"),
        (213...215, "Hotland"), (216...223, "New Home"), (224...229, "Ruins"), (230...240, "New Home"), (242...242, "Hotland"),
        (243...263, "True Lab"), (265...266, "Snowdin"), (268...277, "Waterfall"), (296...298, "Hotland"), (299...299, "Snowdin"),
        (300...300, "Ruins"), (301...301, "Snowdin"), (302...304, "Waterfall"),
    ]

    // MARK: DELTARUNE

    static func deltarune(_ text: String, chapter: Int, slot: Int, settings: String) -> SaveSummary? {
        var lines = split(text)
        while let last = lines.last, last.allSatisfy(\.isWhitespace) { lines.removeLast() }
        // name, 6 other names, 3 in the party, gold, xp, lv, ... plot, room, time
        guard lines.count > 100, let level = number(lines[12]), let room = number(lines[lines.count - 2]),
              let time = number(lines[lines.count - 1]) else { return nil }
        let finished = slot > 2
        return SaveSummary(title: "Chapter \(chapter), slot \(slot % 3 + 1)" + (finished ? ", finished" : ""),
                           name: String(lines[0]), level: level, place: finished ? nil : area(of: room, in: deltaruneAreas),
                           seconds: time / 30, route: isSideB(settings, chapter: chapter, slot: slot) ? "Weird route" : nil)
    }

    /// dr.ini notes it for each slot, from chapter 4 on for the chapters before too.
    private static func isSideB(_ settings: String, chapter: Int, slot: Int) -> Bool {
        var here = false
        for line in split(settings) {
            if line.hasPrefix("[") { here = line == "[G_\(chapter)_\(slot)]" }
            guard here, line.hasPrefix("SideB=") else { continue }
            return (Double(line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))) ?? 0) > 0
        }
        return false
    }

    /// The game's own numbers for its rooms, which stay the same between versions.
    private static let deltaruneAreas: [(ClosedRange<Int>, String)] = [
        (10283...10314, "Hometown"), (10315...10324, "Dark World"), (10325...10329, "Castle Town"), (10330...10353, "Field"),
        (10354...10385, "Forest"), (10386...10411, "Card Castle"), (20003...20004, "Queen's Mansion"), (20028...20064, "Hometown"),
        (20065...20083, "Castle Town"), (20084...20115, "Cyber Field"), (20116...20159, "Cyber City"),
        (20160...20232, "Queen's Mansion"), (20237...20237, "Cyber Field"), (20238...20238, "Queen's Mansion"),
        (20239...20239, "Cyber City"), (20249...20256, "Cyber Field"), (20257...20260, "Cyber City"),
        (20261...20261, "Queen's Mansion"), (20262...20263, "Cyber Field"), (20264...20264, "Cyber City"),
        (20265...20265, "Queen's Mansion"), (20266...20266, "Cyber Field"), (20267...20267, "Queen's Mansion"),
        (20268...20272, "Cyber City"), (20273...20273, "Queen's Mansion"), (20274...20274, "Cyber City"),
        (20276...20276, "Queen's Mansion"), (30094...30108, "TV World"), (30109...30109, "Hometown"), (30111...30124, "TV World"),
        (30126...30126, "Hometown"), (30130...30133, "TV World"), (30134...30134, "Green Room"), (30135...30143, "TV World"),
        (30146...30146, "Cold Place"), (30147...30149, "TV World"), (30150...30163, "Cold Place"), (30165...30176, "TV World"),
        (30178...30185, "Cold Place"), (30187...30217, "TV World"), (30218...30218, "Cold Place"), (30220...30243, "TV World"),
        (40014...40059, "Hometown"), (40060...40073, "Castle Town"), (40101...40106, "Dark Sanctuary"), (40107...40107, "Hometown"),
        (40108...40148, "Dark Sanctuary"), (40149...40149, "Hometown"), (40150...40151, "Dark Sanctuary"),
        (40154...40155, "Castle Town"), (40159...40166, "Hometown"), (40167...40168, "Castle Town"),
        (40171...40185, "Dark Sanctuary"), (40192...40192, "Second Sanctuary"), (40193...40195, "Hometown"),
        (40205...40208, "Dark Sanctuary"), (40209...40209, "Hometown"), (40210...40231, "Dark Sanctuary"),
        (40232...40232, "Third Sanctuary"), (40233...40233, "Dark Sanctuary"), (40234...40234, "Hometown"),
        (40235...40246, "Dark Sanctuary"), (40247...40247, "Castle Town"), (40248...40260, "Second Sanctuary"),
        (40261...40262, "Dark Sanctuary"), (40263...40265, "TV World"), (40267...40270, "Second Sanctuary"),
        (40271...40282, "Third Sanctuary"), (40283...40283, "Second Sanctuary"), (40284...40285, "Dark Sanctuary"),
        (40286...40287, "Third Sanctuary"), (40291...40292, "Hometown"), (40296...40298, "Second Sanctuary"),
        (40299...40300, "Castle Town"), (40301...40306, "Second Sanctuary"), (40307...40308, "Third Sanctuary"),
        (40309...40309, "Second Sanctuary"), (40310...40314, "Third Sanctuary"), (40315...40315, "Dark Sanctuary"),
        (40317...40317, "Third Sanctuary"), (40321...40325, "Castle Town"), (50013...50024, "Hometown"),
        (50054...50114, "Castle Town"), (50122...50152, "Garden"), (50161...50170, "Cliffs"), (50181...50248, "Flower Castle"),
    ]
}
