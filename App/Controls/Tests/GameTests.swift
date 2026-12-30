// Compiled together with Game.swift in the UndertaleTests target; no app host needed. All files are made up.
import XCTest

final class GameTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func make(_ paths: String...) throws {
        for path in paths {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
    }

    private func error(of picked: URL) -> String {
        do { _ = try DeltaruneTree.plan(picked: picked) } catch { return error.localizedDescription }
        return ""
    }

    func testGamesKeepApart() {
        XCTAssertEqual(Game.undertale.savesFolder.lastPathComponent, "Saves")
        XCTAssertEqual(Game.undertale.backupsFolder.lastPathComponent, "Save Backups")
        XCTAssertEqual(Game.undertale.importedFolder.lastPathComponent, "Game")
        XCTAssertFalse(Game.deltarune.savesFolder.path.hasPrefix(Game.undertale.savesFolder.path + "/"))
        XCTAssertTrue(Game.undertale.accepts(wad: 16, internalName: "Undertale"))
        XCTAssertFalse(Game.undertale.accepts(wad: 17, internalName: "UNDERTALE"))
        XCTAssertTrue(Game.deltarune.accepts(wad: 17, internalName: "Deltarune"))
        XCTAssertFalse(Game.deltarune.accepts(wad: 16, internalName: "UNDERTALE"))
    }

    func testSaveNames() {
        for name in ["filech1_0", "filech5_3_b", "dr.ini", "true_config.ini", "keyconfig_0.ini", "config_1.ini"] {
            XCTAssertTrue(Game.deltarune.isKnownSave(name) && Game.deltarune.takesSave(named: name), name)
            XCTAssertFalse(Game.undertale.isKnownSave(name), name)
        }
        for name in ["data.win", "a.exe", ".hidden", "a\\b", "audiogroup1.dat"] {
            XCTAssertFalse(Game.deltarune.takesSave(named: name), name)
        }
        XCTAssertTrue(Game.undertale.isKnownSave("file0"))
    }

    func testTreeFromOneLevelAboveSkipsProgramsAndSymlinks() throws {
        try make("D/data.win", "D/DELTARUNE.exe", "D/x.dll", "D/mus/a.ogg", "D/chapter1_windows/data.win",
                 "D/chapter1_windows/lang/en.json", "D/chapter2_windows/data.win", "outside")
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("D/link"),
                                                   withDestinationURL: folder.appendingPathComponent("outside"))
        let expected: Set = ["data.win", "mus/a.ogg", "chapter1_windows/data.win",
                             "chapter1_windows/lang/en.json", "chapter2_windows/data.win"]
        for picked in [folder!, folder.appendingPathComponent("D")] {
            let plan = try DeltaruneTree.plan(picked: picked)
            XCTAssertEqual(Set(plan.files.map(\.path)), expected)
            XCTAssertEqual(plan.chapters, [1, 2])
            XCTAssertEqual(plan.bytes, 5)
        }
    }

    func testMusicIsFoundWhereverItLanded() throws {
        try make("DELTARUNE/data.win", "DELTARUNE/chapter1_windows/data.win")
        let game = folder.appendingPathComponent("DELTARUNE")
        XCTAssertEqual(try DeltaruneTree.plan(picked: game).songs, 0)
        XCTAssertThrowsError(try DeltaruneTree.musicPlan(picked: game))
        try make("mus/a.ogg") // beside the game
        XCTAssertEqual(try DeltaruneTree.plan(picked: folder).songs, 1)
        try make("DELTARUNE/mus/mus/a.ogg", "DELTARUNE/mus/mus/b.ogg") // twice
        let nested = try DeltaruneTree.plan(picked: game)
        XCTAssertEqual(nested.files.map(\.path).filter { $0.hasPrefix("mus") }.sorted(), ["mus/a.ogg", "mus/b.ogg"])
        try make("DELTARUNE/mus 2/a.ogg", "DELTARUNE/mus 2/b.ogg", "DELTARUNE/mus 2/c.ogg")
        XCTAssertEqual(try DeltaruneTree.plan(picked: game).songs, 3)
        let alone = try DeltaruneTree.musicPlan(picked: folder.appendingPathComponent("mus"))
        XCTAssertEqual(alone.files.map(\.path), ["a.ogg"])
        XCTAssertEqual(try DeltaruneTree.musicPlan(picked: game).songs, 3)
    }

    func testBrokenCopies() throws {
        try make("half/data.win", "half/chapter1_windows/lang/en.json",
                 "mac/DELTARUNE.app/Contents/Resources/game.ios", "noroot/chapter1_windows/data.win")
        XCTAssertTrue(error(of: folder.appendingPathComponent("half")).contains("Chapter 1 is incomplete"))
        XCTAssertTrue(error(of: folder.appendingPathComponent("mac")).contains("Mac copy"))
        XCTAssertTrue(error(of: folder.appendingPathComponent("noroot")).contains("data.win is missing"))
        XCTAssertThrowsError(try DeltaruneTree.checkSpace(needed: 850_000_000, available: 900_000_000))
        XCTAssertNoThrow(try DeltaruneTree.checkSpace(needed: 850_000_000, available: nil))
    }

    // MARK: Saves

    func testUndertaleSummary() throws {
        var lines = [String](repeating: "0", count: 549)
        func set(_ values: [Int: String]) { for (index, value) in values { lines[index] = value } }
        set([0: "Chara", 1: "3 ", 11: "0", 547: "90", 548: "117000.00"]) // 65 minutes at 30 steps a second
        var save = try XCTUnwrap(SaveSummary.undertale(lines.joined(separator: "\r\n")))
        XCTAssertEqual(save.clock, "\(save.seconds / 60):" + String(format: "%02d", save.seconds % 60))
        XCTAssertEqual(save.detail, "LV 3, 1 h 5 min, Waterfall, No kills")
        set([11: "40", 30 + 202: "20", 30 + 45: "4", 30 + 52: "1", 30 + 53: "1", 30 + 54: "1", 30 + 57: "2", 30 + 203: "16"])
        save = try XCTUnwrap(SaveSummary.undertale(lines.joined(separator: "\n")))
        XCTAssertEqual(save.route, "Genocide so far")
        set([30 + 57: "0"])
        XCTAssertEqual(SaveSummary.undertale(lines.joined(separator: "\n"))?.route, "40 kills")
        XCTAssertNil(SaveSummary.undertale("Chara\n3\n"))
        XCTAssertNil(SaveSummary.undertale(""))
    }

    func testDeltaruneSummaries() throws {
        var lines = [String](repeating: "0", count: 3000)
        (lines[0], lines[12], lines[2998], lines[2999]) = ("KRIS", "1", "40228", "54000")
        let text = lines.joined(separator: "\n")
        for name in ["filech4_1", "filech4_4", "filech4_9"] {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        try Data("junk".utf8).write(to: folder.appendingPathComponent("filech1_0"))
        try Data("[G_4_0]\r\nSideB=\"1.000000\"\r\n[G_4_1]\r\nSideB=\"1.000000\"\r\n".utf8).write(to: folder.appendingPathComponent("dr.ini"))
        let saves = SaveSummary.all(of: .deltarune, in: folder)
        XCTAssertEqual(saves.map(\.title), ["Chapter 4, slot 2", "Chapter 4, slot 2, finished"])
        XCTAssertEqual(saves.first?.detail, "LV 1, 30 min, Dark Sanctuary, Weird route")
        XCTAssertNil(saves.last?.route)
    }

    // MARK: Dojo records

    func testEndless() throws {
        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let order = DojoRecords.endlessOrder([1, 2, 3], count: 100)
        XCTAssertEqual(order.count, 100)
        XCTAssertFalse(zip(order, order.dropFirst()).contains { $0 == $1 })
        XCTAssertEqual(DojoRecords.endlessOrder([1], count: 100), [])
        XCTAssertEqual(DojoRecords.endless(won: 3, key: "a", practice: false, in: defaults), "3 fights won before the end.\nThat is one to beat.")
        XCTAssertEqual(DojoRecords.endless(won: 9, key: "a", practice: true, in: defaults), "9 fights won before the end.\nPractice is not recorded.")
        XCTAssertEqual(DojoRecords.endless(won: 1, key: "a", practice: false, in: defaults), "1 fight won before the end.\nBest: 3")
        XCTAssertEqual(DojoRecords.endless(won: 4, key: "a", practice: false, in: defaults), "4 fights won before the end.\nNew best! Before: 3")
    }

    func testDojoRecords() throws {
        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        func fight(_ won: Int, _ seconds: Double, hits: Int, of count: Int = 1, practice: Bool = false) -> String? {
            DojoRecords.finish(DojoResult(won: won, of: count, seconds: seconds, hits: hits), title: "a", practice: practice, in: defaults)
        }
        XCTAssertEqual(fight(1, 61.23, hits: 2), "You won!\nTime 1:01.2")
        XCTAssertEqual(fight(1, 50, hits: 0), "You won!\nTime 0:50.0\nNo hits taken!\nNew best! Before: 1:01.2\n2 wins in a row")
        XCTAssertNotNil(fight(1, 10, hits: 0, practice: true))
        var record = try XCTUnwrap(DojoRecords.all(in: defaults)["a"])
        XCTAssertEqual(record.summary, "0:50.0, no hits, streak 2")
        XCTAssertNil(fight(0, 5, hits: 9))
        record = try XCTUnwrap(DojoRecords.all(in: defaults)["a"])
        XCTAssertEqual(record, DojoRecord(best: 50, noHit: true, streak: 0, longest: 2, wins: 2, tries: 1))
        XCTAssertEqual(record.summary, "0:50.0, no hits, longest 2, 1 try since")
        XCTAssertEqual(fight(2, 5, hits: 9, of: 3), "You won 2 of 3 fights.")
        XCTAssertNil(DojoRecords.all(in: defaults)["b"])

        for _ in 0..<2 { _ = DojoRecords.finish(DojoResult(won: 0, of: 1, seconds: 5, hits: 9), title: "hard", practice: false, in: defaults) }
        XCTAssertEqual(DojoRecords.all(in: defaults)["hard"]?.summary, "2 tries")
        XCTAssertEqual(DojoRecords.finish(DojoResult(won: 1, of: 1, seconds: 5, hits: 9), title: "hard", practice: false, in: defaults), "You won!\nTime 0:05.0\nIt took 3 tries")

        for (seconds, splits) in [(30.0, [10.0, 20, 30]), (40, [1, 2, 40]), (25, [12, 18, 25])] {
            _ = DojoRecords.finish(DojoResult(won: 3, of: 3, seconds: seconds, hits: 1, splits: splits), title: "rush", practice: false, in: defaults)
        }
        let best = DojoRecords.all(in: defaults)["rush"]?.splits
        XCTAssertEqual(best, [12, 18, 25])
        XCTAssertEqual(DojoRecords.split([10, 19.5], best: best), "0:19.5 (+1.5)")
        XCTAssertEqual(DojoRecords.split([10], best: best), "0:10.0 (-2.0)")
        XCTAssertEqual(DojoRecords.split([10], best: nil), "0:10.0")
    }

    func testMoods() throws {
        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let moods = [Mood(page: "home", when: ["fight": [3, 3]], text: "lost", rest: 1), Mood(page: "home", when: ["minutes": [60, 999], "kills": [0, 0]], text: "kind", rest: 7),
                     Mood(page: "dojo", when: [:], text: "other", rest: 1)]
        func say(_ state: [String: Int], _ day: Int) -> String? { Mood.say("home", state, today: day, of: moods, in: defaults) }
        XCTAssertNil(say([:], 1))
        XCTAssertNil(say(["minutes": 70], 1)) // what is not known is not true
        XCTAssertEqual(say(["fight": 3, "minutes": 70, "kills": 0], 1), "lost")
        XCTAssertEqual(say(["fight": 3, "minutes": 70, "kills": 0], 1), "kind")
        XCTAssertNil(say(["fight": 3, "minutes": 70, "kills": 0], 1))
        XCTAssertEqual(say(["fight": 3], 2), "lost")
        XCTAssertNil(say(["minutes": 70, "kills": 0], 7))
        XCTAssertEqual(say(["minutes": 70, "kills": 0], 8), "kind")
    }

    func testMoments() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0)), now = Date(timeIntervalSince1970: 1_798_246_800) // 26 December 2026, 01:00
        for (ago, text) in [(1800.0, "Today 00:30"), (7200, "Yesterday 23:00"), (86400 * 3, "23 Dec 01:00"), (86400 * 400, "21 Nov 2025 01:00")] {
            XCTAssertEqual(SaveSummary.moment(now.addingTimeInterval(-ago), now: now, in: zone), text)
        }
    }

    func testSavesInZip() throws {
        func join(_ numbers: (Int, Int)...) -> [UInt8] { numbers.flatMap { value, bytes in (0..<bytes).map { UInt8(value >> (8 * $0) & 255) } } }
        func zip(_ files: [(String, String)], claim: Int? = nil) -> Data {
            var body: [UInt8] = [], table: [UInt8] = []
            for (name, text) in files {
                let size = text.utf8.count
                table += join((0x02014B50, 4), (20, 2), (20, 2), (0, 2), (0, 2), (0, 4), (0, 4), (size, 4), (claim ?? size, 4), (name.utf8.count, 2), (0, 2), (0, 2), (0, 2), (0, 2), (0, 4), (body.count, 4)) + Array(name.utf8)
                body += join((0x04034B50, 4), (20, 2), (0, 2), (0, 2), (0, 4), (0, 4), (size, 4), (size, 4), (name.utf8.count, 2), (0, 2)) + Array(name.utf8) + Array(text.utf8)
            }
            return Data(body + table + join((0x06054B50, 4), (0, 2), (0, 2), (files.count, 2), (files.count, 2), (table.count, 4), (body.count, 4), (0, 2)))
        }
        let mixed = zip([("UNDERTALE/File0", "a"), ("../../undertale.ini", "b"), ("extras_titles.ini", "d"), ("readme.txt", "no"), ("DELTARUNE\\filech1_0", "c"), ("__MACOSX/._file0", "no")])
        XCTAssertEqual(try Game.undertale.saves(inZip: mixed), ["file0": Data("a".utf8), "undertale.ini": Data("b".utf8), "extras_titles.ini": Data("d".utf8)])
        XCTAssertEqual(try Game.deltarune.saves(inZip: zip([("x/filech1_0", "c"), ("x/empty_0", "")])), ["filech1_0": Data("c".utf8), "empty_0": Data()])
        XCTAssertThrowsError(try Game.undertale.saves(inZip: zip([("file0", "a")], claim: 1 << 30)))
        XCTAssertThrowsError(try Game.undertale.saves(inZip: Data("not a zip".utf8)))
    }

    // MARK: Updates

    func testUpdates() throws {
        func source(_ build: String, _ url: String) -> Data {
            Data("""
            {"name": "x", "apps": [{"name": "y", "versions": [
            {"version": "0.50", "buildVersion": "\(build)", "date": "2026-12-24", "downloadURL": "\(url)", "size": 1}]}]}
            """.utf8)
        }
        let link = "https://example.com/a.ipa?build=50"
        let update = try XCTUnwrap(UpdateInfo.newer(than: 49, in: source("50", link)))
        XCTAssertEqual(update.version, "0.50")
        XCTAssertEqual(update.installLink(for: "sidestore")?.absoluteString,
                       "sidestore://install?url=https%3A%2F%2Fexample.com%2Fa.ipa%3Fbuild%3D50")
        XCTAssertNil(try UpdateInfo.newer(than: 50, in: source("50", link)))
        XCTAssertNil(try UpdateInfo.newer(than: 1, in: source("50", "http://example.com/a.ipa")))
        XCTAssertThrowsError(try UpdateInfo.newer(than: 1, in: Data("404".utf8)))
    }

    // MARK: Update files

    func testUpdatePacks() throws {
        func pack(_ name: String, _ version: Int, _ files: [String: Data], minBuild: Int = 0) throws -> UpdatePack {
            let plist: [String: Any] = ["format": 1, "name": name, "version": version, "files": files, "minBuild": minBuild]
            return try UpdatePack.read(PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0), build: 44)
        }
        let a = Data("a".utf8), b = Data("b".utf8), store = PackStore(root: folder)
        for name in ["../x.png", "a/b.png", "data.win", "file0", "applied.json", "x.PNG", "x.png\n"] {
            XCTAssertThrowsError(try pack("P", 1, [name: a]), name)
        }
        XCTAssertThrowsError(try pack("P", 1, ["x.png": a], minBuild: 45))
        XCTAssertThrowsError(try pack("P", 1, [:]))
        XCTAssertThrowsError(try UpdatePack.read(Data("junk".utf8), build: 44))
        XCTAssertThrowsError(try pack("P", 1, ["lists.json": Data(#"{"areas": {"1": [1, 2]}}"#.utf8)]))
        XCTAssertNoThrow(try pack("P", 1, ["lists.json": Data(#"{"areas": {"1": [1, 2, 3]}, "rushes": {"undertale": [{"name": "D", "fights": ["Doggo"]}]}}"#.utf8)]))

        func read(_ name: String) -> Data? { store.file(name).flatMap { try? Data(contentsOf: $0) } }
        XCTAssertFalse(store.canUndo)
        try store.install(pack("One", 1, ["x.png": a, "y.png": a])) { _ in }
        try store.install(pack("Two", 1, ["y.png": b])) { _ in }
        XCTAssertEqual([read("x.png"), read("y.png")], [a, b])
        XCTAssertEqual(store.applied, [.init(name: "One", version: 1, files: ["x.png"]), .init(name: "Two", version: 1, files: ["y.png"])])
        // A new version leaves nothing of the old one behind, and a refused one changes nothing.
        try store.install(pack("One", 2, ["z.png": a])) { _ in }
        XCTAssertEqual([read("x.png"), read("y.png"), read("z.png")], [nil, b, a])
        XCTAssertThrowsError(try store.install(pack("Bad", 1, ["y.png": a])) { _ in throw ShellError("no") })
        XCTAssertEqual(read("y.png"), b)
        try store.undo()
        XCTAssertEqual([read("x.png"), read("z.png")], [a, nil])
        XCTAssertFalse(store.canUndo)
        try store.removeAll()
        XCTAssertEqual(store.applied, [])
        XCTAssertNil(read("x.png"))
        try store.undo()
        XCTAssertEqual(read("x.png"), a)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Packs"])
    }

    // MARK: The icon of an update

    func testIpaIcon() throws {
        XCTAssertEqual(IpaIcon.crc(Data("123456789".utf8)), 0xCBF43926)
        // An archive of nothing but a table with no files, then one with an app
        let empty = Data([0x50, 0x4B, 5, 6] + [UInt8](repeating: 0, count: 18))
        XCTAssertThrowsError(try IpaIcon.add([:], to: empty))
        XCTAssertThrowsError(try IpaIcon.add([:], to: Data("junk".utf8)))
        let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIconName": "AppIcon", "CFBundleVersion": "46"], format: .xml, options: 0)
        let packed = try (plist as NSData).compressed(using: .zlib) as Data, name = Data("Payload/A.app/Info.plist".utf8)
        func le(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> (8 * $0) & 255) }) }
        func join(_ parts: Data...) -> Data { parts.reduce(into: Data()) { $0.append($1) } }
        XCTAssertEqual(try IpaIcon.wanted(by: empty), [:])
        let common = join(le(20, 2), le(0, 2), le(8, 2), le(0, 4), le(IpaIcon.crc(plist), 4), le(packed.count, 4), le(plist.count, 4), le(name.count, 2), le(0, 2))
        let local = join(le(0x04034B50, 4), common, name, packed)
        let record = join(le(0x02014B50, 4), le(20, 2), common, le(0, 6), le(0, 4), le(0, 4), name)
        let ipa = join(local, record, le(0x06054B50, 4), le(0, 4), le(1, 2), le(1, 2), le(record.count, 4), le(local.count, 4), le(0, 2))

        let png = Data("png".utf8), made = try IpaIcon.add(["GameIcon60x60@2x.png": png, "Icon-dog60x60@2x.png": png], to: ipa)
        let entries = try IpaIcon.read(made).0
        XCTAssertEqual(entries.map(\.name), ["Payload/A.app/GameIcon60x60@2x.png", "Payload/A.app/Icon-dog60x60@2x.png", "Payload/A.app/Info.plist"])
        XCTAssertEqual(try IpaIcon.contents(of: entries[0], in: made), png)
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: IpaIcon.contents(of: entries[2], in: made), format: nil) as? [String: Any])
        XCTAssertNil(info["CFBundleIconName"])
        XCTAssertEqual((info["CFBundleIcons"] as? [String: [String: Any]])?["CFBundleAlternateIcons"]?.keys.sorted(), ["dog"])
        XCTAssertEqual(info["CFBundleVersion"] as? String, "46")

        XCTAssertEqual(try IpaIcon.wanted(by: made), [:])
        let list = Data(#"{"new": "5 spr_new 0", "../bad": "5 spr_new 0", "worse": "5 ../x 0"}"#.utf8)
        XCTAssertEqual(try IpaIcon.wanted(by: IpaIcon.add(["icons.json": list], to: ipa)), ["new": "5 spr_new 0"])
    }

    // MARK: The wardrobe

    func testWardrobe() throws {
        XCTAssertEqual(Set(Cosmetic.all.map { $0.kind.rawValue + $0.id }).count, Cosmetic.all.count)
        for kind in Cosmetic.Kind.allCases {
            let first = try XCTUnwrap(Cosmetic.of(kind).first)
            XCTAssertNil(first.award)
            XCTAssertEqual(first.value, "")
        }
        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(Cosmetic.chosen(.soul, in: defaults).id, "red")
        defaults.set("blue", forKey: Cosmetic.Kind.soul.key)
        let blue = Cosmetic.chosen(.soul, in: defaults)
        XCTAssertEqual(Cosmetic.soulColour(blue.value), 0x3C6CFF)
        XCTAssertFalse(blue.isUnlocked(by: [:]))
        XCTAssertTrue(blue.isUnlocked(by: ["ut_snowdin": Date()]))
        defaults.set("gone", forKey: Cosmetic.Kind.soul.key)
        XCTAssertEqual(Cosmetic.chosen(.soul, in: defaults).id, "red")
        XCTAssertEqual([Cosmetic.soulColour(""), Cosmetic.soulColour("rainbow"), Cosmetic.soulColour("FFFFFF")], [0, -1, 0xFFFFFF])
    }

    func testStats() throws {
        let name = "stats-test", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        for (seconds, day) in [(7000.0, 1), (400, 1), (100, 2)] { Stats.played(seconds, game: "deltarune", today: day, in: defaults) }
        let won = DojoResult(won: 1, of: 1, seconds: 5, hits: 0), hit = DojoResult(won: 1, of: 1, seconds: 5, hits: 2)
        for (result, title) in [(won, "deltarune|A|LV 1"), (won, "deltarune|A|LV 1"), (hit, "deltarune|B|LV 1"), (won, "undertale|A|LV 1")] { _ = DojoRecords.finish(result, title: title, practice: false, in: defaults) }
        XCTAssertEqual(Stats.lines(game: "deltarune", in: defaults).map(\.value), ["2 h 5 min", "2", "3", "1", "2"])
    }

    func testSurprises() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func date(_ month: Int, _ day: Int, _ hour: Int = 12) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
        }
        for (hour, sky) in [(0, Surprises.Sky.night), (4, .night), (5, .dusk), (7, .day), (16, .day), (17, .dusk), (20, .dusk), (21, .night)] { XCTAssertEqual(Surprises.sky(hour: hour), sky) }
        for (last, row, now) in [(0, 0, 1), (9, 3, 3), (8, 3, 4), (7, 3, 1), (10, 3, 3), (11, 3, 1)] { XCTAssertEqual(Surprises.watered(last: last, row: row, today: 9), now) }
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 3600))
        XCTAssertEqual(Surprises.dayNumber(Date(timeIntervalSince1970: 86400 - 3601), in: zone), 0)
        XCTAssertEqual(Surprises.dayNumber(Date(timeIntervalSince1970: 86400 - 3600), in: zone), 1)
        // The same days as in Android/tests/SeasonTest.java
        for (month, day, light, dark) in [(12, 24, "snow", "snow"), (12, 27, "", ""), (12, 31, "confetti", "confetti"), (1, 1, "confetti", "confetti"), (1, 2, "", ""),
                                          (9, 15, "petals", "petals"), (10, 24, "", ""), (10, 25, "bats", "bats"), (10, 31, "bats", "confetti"), (11, 1, "", "")] {
            XCTAssertEqual(Surprises.season(on: try date(month, day), dark: false, in: calendar)?.rawValue ?? "", light)
            XCTAssertEqual(Surprises.season(on: try date(month, day), dark: true, in: calendar)?.rawValue ?? "", dark)
        }
        XCTAssertNotEqual(Surprises.line(on: try date(10, 31), luck: 5, dark: true, in: calendar), Surprises.line(on: try date(10, 31), luck: 5, in: calendar))
        XCTAssertTrue(Surprises.line(on: try date(12, 25), luck: 5, in: calendar).contains("snowing"))
        XCTAssertTrue(Surprises.line(on: try date(6, 2, 3), luck: 5, in: calendar).contains("late"))
        XCTAssertEqual(Surprises.line(on: try date(6, 2), luck: 66, in: calendar), "* ...")
        XCTAssertEqual(Surprises.line(on: try date(12, 25), luck: 34, in: calendar), Surprises.ring)
        XCTAssertTrue(Surprises.lines.contains(Surprises.line(on: try date(6, 2), luck: 100, in: calendar)))
    }

    // MARK: Challenge of the day, and the phone

    func testChallenges() throws {
        // The same numbers as in Android/tests/ChallengeTest.java
        let one = try XCTUnwrap(Challenge.of(day: 20811, game: .undertale, bosses: 27)), two = try XCTUnwrap(Challenge.of(day: 20811, game: .deltarune, bosses: 30))
        XCTAssertEqual([one.boss, one.level, two.boss], [10, 19, 1])
        XCTAssertEqual([one.text, two.text], ["Three hits end it", "1.5x speed"])
        XCTAssertNil(Challenge.of(day: 1, game: .undertale, bosses: 0))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Auckland"))
        XCTAssertEqual(Challenge.day(of: try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 0, minute: 5))), in: calendar), 20811)

        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for day in [10, 10, 11, 13] { ChallengeLog.win(day, game: .undertale, in: defaults) }
        XCTAssertEqual(ChallengeLog.load(.undertale, in: defaults), ChallengeLog(last: 13, streak: 1, total: 3))
        XCTAssertEqual(ChallengeLog.load(.deltarune, in: defaults).total, 0)

        let numbers = ["0001", "0002", "0003"].reduce(into: [:]) { $0[$1] = PhoneCall(text: $1) }
        XCTAssertEqual(["0001", "0001", "9999", "0002"].map { Phone.call($0, in: defaults, numbers: numbers).three }, [false, false, false, false])
        XCTAssertTrue(Phone.call("0003", in: defaults, numbers: numbers).three)
    }

    // MARK: Achievements

    func testWorkshop() {
        let defaults = UserDefaults(suiteName: "workshop-test")!
        defaults.removePersistentDomain(forName: "workshop-test")
        let secret = Workshop.scrambled("000011112222")
        for number in ["8000", "0000", "1111"] { XCTAssertNil(Workshop.call(number, secret: secret, in: defaults)) }
        XCTAssertNotNil(Workshop.call("2222", secret: secret, in: defaults))
        let friend = Cosmetic.all.first { $0.id == "friend" }!
        XCTAssertNotNil(Workshop.call(friend.code, in: defaults))
        XCTAssertEqual(defaults.stringArray(forKey: "wardrobe.given"), [friend.code])
        XCTAssertNil(Workshop.call("1225", in: defaults))
        XCTAssertNotNil(Workshop.call("8999", in: defaults))
        XCTAssertNil(Workshop.call(friend.code, in: defaults))
        XCTAssertNil(defaults.stringArray(forKey: "wardrobe.given"))
        XCTAssertEqual(Set(Cosmetic.all.map(\.code)).count, Cosmetic.all.count)
        XCTAssertEqual(Cosmetic.all[0].code, "8101")
    }

    func testFanFights() {
        XCTAssertEqual(FanFight.members(of: ["a/", "a/game.exe", "a/Audiogroup1.dat", "a\\data.win", "b/x.ogg", "a/x.ogg", "a/y.dll"]), ["a/Audiogroup1.dat", "a\\data.win", "a/x.ogg"])
        XCTAssertEqual(FanFight.members(of: ["data.win", "options.ini", "sub/options.ini"]), ["data.win", "options.ini"])
        XCTAssertEqual(FanFight.members(of: ["readme.txt"]), [])
        XCTAssertEqual(FanFight.members(of: ["c/fight.txt", "c/index.html", "c/index.audio.worklet.js", "c/index.pck", "c/other.html", "index.js"]), ["c/fight.txt", "c/index.html", "c/index.audio.worklet.js", "c/index.pck"])
        XCTAssertEqual(Set(FanFight.all.map(\.id)).count, FanFight.all.count)
        let saves = FanFight.all.map(\.savesFolder) + Game.allCases.map(\.savesFolder)
        XCTAssertEqual(Set(saves).count, saves.count)
    }

    func testAwards() throws {
        func list(_ json: String) throws -> [Award] { try Award.read(Data(json.utf8)) }
        let one = #"{"id": "a", "game": "undertale", "title": "A", "text": "", "when": "kills=0&room=room_tundra1"}"#
        let sans = #"{"id": "s", "game": "undertale", "title": "S", "text": "", "dojo": "Sans", "noHit": true}"#
        let two = #"{"id": "t", "game": "deltarune", "title": "T", "text": "", "wins": 2}"#
        let awards = try list("[\(one), \(sans), \(two)]")
        XCTAssertThrowsError(try list("[\(one), \(one)]"))
        XCTAssertThrowsError(try list(#"[{"id": "a", "game": "undertale", "title": "A", "text": ""}]"#))
        XCTAssertThrowsError(try list(#"[{"id": "a b", "game": "undertale", "title": "A", "text": "", "wins": 1}]"#))
        XCTAssertThrowsError(try list(#"[{"id": "a", "game": "undertale", "title": "A", "text": "", "when": "gold=1\nb gold=2"}]"#))
        XCTAssertEqual(Award.merge([awards, try list(two.replacingOccurrences(of: "\"T\"", with: "\"New\"").wrapped)]).map(\.title), ["A", "S", "New"])

        var records = ["undertale|New Home: Sans|LV 1": DojoRecord(wins: 1), "deltarune|Chapter 1: King": DojoRecord(wins: 3),
                       "deltarune|Main boss rush|heal": DojoRecord(streak: 0, wins: 0)]
        XCTAssertEqual(awards.map { $0.isEarned(by: records) }, [false, false, false])
        records["undertale|New Home: Sans|LV 1"]?.noHit = true
        records["deltarune|Main boss rush|heal"]?.wins = 1
        XCTAssertEqual(awards.map { $0.isEarned(by: records) }, [false, true, true])

        let name = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(AwardBook.unlock([awards[0]], in: defaults).map(\.id), ["a"])
        XCTAssertEqual(AwardBook.unlock(awards, in: defaults).map(\.id), ["s", "t"])
        XCTAssertEqual(Set(AwardBook.unlocked(in: defaults).keys), ["a", "s", "t"])
    }
}

private extension String {
    var wrapped: String { "[\(self)]" }
}
