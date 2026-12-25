import Foundation

/// Launcher --selftest [a song.ogg]: with made-up folders and a stand-in for Discord. 0 = fine.
enum SelfTest {
    private static func same<T: Equatable>(_ a: T, _ b: T, line: Int = #line) throws { if a != b { throw Problem("line \(line): \(a) instead of \(b)") } }

    static func run() -> Int32 {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("launcher test \u{e9} " + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try steam(folder)
            try saves(folder)
            try pieces(folder)
            try discordFrames()
            print("fine")
            return 0
        } catch { print(error.localizedDescription); return 1 }
    }

    private static func write(_ text: String, _ file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private static func steam(_ folder: URL) throws {
        Installed.support = folder.appendingPathComponent("Support")
        let undertale = Installed.undertale, deltarune = Installed.deltarune
        try same(undertale.find(nil) || undertale.folder != nil, false) // no Steam at all
        let steam = folder.appendingPathComponent("Support/Steam"), other = folder.appendingPathComponent("Other disk"), common = other.appendingPathComponent("steamapps/common")
        try write("\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"\(steam.path)\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"\(other.path)\"\n\t}\n}", steam.appendingPathComponent("steamapps/libraryfolders.vdf"))
        try write("\"AppState\"\n{\n\t\"appid\"\t\"391540\"\n\t\"installdir\"\t\t\"Undertale\"\n}", other.appendingPathComponent("steamapps/appmanifest_391540.acf"))
        try write("\"installdir\"\t\t\"../..\"", other.appendingPathComponent("steamapps/appmanifest_1671210.acf"))
        let ut = common.appendingPathComponent("Undertale"), dr = common.appendingPathComponent("DELTARUNE"), utData = ut.appendingPathComponent("UNDERTALE.app/Contents/Resources"), drData = dr.appendingPathComponent("DELTARUNE.app/Contents/Resources")
        for file in [utData.appendingPathComponent("game.ios"), drData.appendingPathComponent("game.ios"), drData.appendingPathComponent("chapter1_mac/game.ios"), drData.appendingPathComponent("chapter12_mac/game.ios"), dr.appendingPathComponent("Chapter2.app/Contents/Resources/chapter2_mac/game.ios")] { try write("FORM", file) }
        try same(Installed.libraries().map(\.path), [steam.path, other.path])
        try same(Installed.inLibrary(other, 391540)?.path, ut.path)
        try same(Installed.inLibrary(steam, 391540)?.path, nil)
        try same(Installed.inLibrary(other, 1671210)?.path, nil) // a name may not lead out of the folder
        for game in Installed.both { game.find(nil) }
        try same(undertale.folder?.path, ut.path)
        try same(Installed.data(0)?.resolvingSymlinksInPath().path, utData.appendingPathComponent("game.ios").resolvingSymlinksInPath().path) // /var is /private/var
        try same(undertale.savesFolder.path, folder.path + "/Support/com.tobyfox.undertale")
        try same(deltarune.folder?.path, nil)
        try same(deltarune.find(ut.path), false) // the wrong game
        try same(undertale.find(dr.path), false)
        try same(undertale.folder?.path, ut.path)
        try same(deltarune.find(dr.appendingPathComponent("DELTARUNE.app").path), true) // the app itself
        try same(deltarune.chapters.keys.sorted(), [1])
        try same(deltarune.find(dr.path), true)
        try same(deltarune.chapters.keys.sorted(), [1, 2])
        try same(Installed.data(3), nil)
    }

    private static func saves(_ folder: URL) throws {
        let game = Installed.undertale, backups = folder.appendingPathComponent("Backups")
        do { _ = try game.backUp(to: backups); throw Problem("an empty backup") } catch { try same(error.localizedDescription, "There are no saves yet.") }
        try write("Chara", game.savesFolder.appendingPathComponent("file0"))
        let before = game.stamp()
        try write("[General]", game.savesFolder.appendingPathComponent("undertale.ini"))
        try write("x", game.savesFolder.appendingPathComponent("other.txt"))
        try same(game.stamp() == before, false)
        try same(game.saves(), ["file0": "Chara", "undertale.ini": "[General]"])
        let name = try game.backUp(to: backups), list = Process(), said = Pipe()
        list.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        list.arguments = ["-Z1", backups.appendingPathComponent(name).path]
        list.standardOutput = said
        try list.run()
        try same(String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "file0\nother.txt\nundertale.ini\n")
        try same(try FileManager.default.contentsOfDirectory(atPath: backups.path), [name]) // no half one is left
        try same(try game.backUp(to: backups) == name, false) // two in one second
    }

    private static func pieces(_ folder: URL) throws {
        let shared = folder.appendingPathComponent("shared"), reader = Reader()
        try write("0123456789", shared.appendingPathComponent("a b.txt"))
        try write("secret", folder.appendingPathComponent("secret.txt"))
        try FileManager.default.createSymbolicLink(at: shared.appendingPathComponent("link.txt"), withDestinationURL: folder.appendingPathComponent("secret.txt"))
        func ask(_ path: String, _ range: String? = nil) -> String {
            var request = URLRequest(url: URL(string: "launcher://x.local/" + path)!)
            if let range = range { request.setValue(range, forHTTPHeaderField: "Range") }
            let answer = reader.answer(request, [shared])
            return "\(answer.0.statusCode) " + String(decoding: answer.1, as: UTF8.self)
        }
        try same(ask("a%20b.txt"), "200 0123456789")
        try same(ask("a%20b.txt", "bytes=0-1"), "206 01")
        try same(ask("a%20b.txt", "bytes=8-"), "206 89")
        try same(ask("a%20b.txt", "bytes=8-99"), "206 89")
        try same(ask("a%20b.txt", "bytes=10-"), "416 ")
        for path in ["", "none.txt", "link.txt", "%2e%2e/secret.txt", "..%2Fsecret.txt"] { try same(ask(path), "404 ") }
        try same(Reader.wave(Data("OggS and nothing".utf8)), nil)
        if CommandLine.arguments.count > 2 {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[2]), to: shared.appendingPathComponent("song.ogg"))
            let answer = reader.answer(URLRequest(url: URL(string: "launcher://x.local/mus/song.ogg.wav")!), [shared])
            try same(answer.0.value(forHTTPHeaderField: "Content-Type"), "audio/wav")
            try same(String(decoding: answer.1.prefix(4), as: UTF8.self), "RIFF")
            if answer.1.count < 10000 { throw Problem("a short song: \(answer.1.count)") }
        }
    }

    private static func discordFrames() throws {
        let folder = "/tmp/launcher-\(ProcessInfo.processInfo.processIdentifier)", gate = NSLock()
        var statuses: [String] = []
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = Discord.socket()
        guard var address = Discord.address(folder + "/discord-ipc-3") else { throw Problem("no address") }
        try same(withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }, 0)
        try same(listen(server, 1), 0)
        try same(Discord.isId("123"), false)
        let discord = Discord(folder: folder) { now in gate.lock(); statuses.append(now); gate.unlock() }
        discord.show("123456789012345678", "DELTARUNE", "Chapter 5, Garden, LV 1", 1_700_000_000)
        let client = accept(server, nil, nil)
        if client < 0 { throw Problem("nobody came") }
        func text(_ kind: Int) throws -> String {
            let got = try Discord.read(client)
            try same(got.kind, kind)
            return String(decoding: got.body, as: UTF8.self)
        }
        let hello = try text(0)
        try same(hello.contains("\"client_id\":\"123456789012345678\"") && hello.contains("\"v\":1"), true)
        try Discord.write(client, 1, ["evt": "READY"])
        let shown = try text(1)
        for part in ["\"SET_ACTIVITY\"", "\"details\":\"DELTARUNE\"", "\"state\":\"Chapter 5, Garden, LV 1\"", "\"start\":1700000000", "\"pid\":\(ProcessInfo.processInfo.processIdentifier)"] where !shown.contains(part) { throw Problem("\(part) is not in \(shown)") }
        try Discord.write(client, 3, Data("ping".utf8)) // answered with the same
        try same(try text(4), "ping")
        try Discord.write(client, 1, [:])
        discord.show(nil, "", "", 0) // switched off: Discord is told to show nothing
        let nothing = try text(1)
        if !nothing.contains("\"activity\":null") { throw Problem("still shown: " + nothing) }
        try Discord.write(client, 1, [:])
        for _ in 0..<100 { gate.lock(); let last = statuses.last; gate.unlock(); if last == "off" { break }; Thread.sleep(forTimeInterval: 0.1) }
        gate.lock(); defer { gate.unlock() }
        try same(Array(statuses.suffix(2)), ["on", "off"])
    }
}
