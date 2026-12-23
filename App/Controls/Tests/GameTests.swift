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
}
