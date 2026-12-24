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
        XCTAssertEqual(record, DojoRecord(best: 50, noHit: true, streak: 0, longest: 2, wins: 2))
        XCTAssertEqual(fight(2, 5, hits: 9, of: 3), "You won 2 of 3 fights.")
        XCTAssertNil(DojoRecords.all(in: defaults)["b"])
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
}
