import Foundation

/// Rich Presence through the socket that the Discord app on this Mac listens on: frames of a kind, a length and JSON.
/// It needs no account and no password; the application ID only says which name and pictures Discord shows.
final class Discord {
    private struct Shown: Equatable { var id: String?, details = "", state = "", start = 0 }
    private static let handshake = 0, frame = 1, close = 2, ping = 3, pong = 4
    private let gate = NSLock(), wake = DispatchSemaphore(value: 0), folder: String, tell: (String) -> Void
    private var wanted = Shown(), status = ""

    /// `tell` gets "off", "none" (no ID), "waiting" (no Discord) or "on", on another thread.
    init(folder: String = NSTemporaryDirectory(), tell: @escaping (String) -> Void) {
        self.folder = folder
        self.tell = tell
        let thread = Thread { self.run() }
        thread.name = "Discord"
        thread.start()
    }

    /// Without an ID nothing is shown.
    func show(_ id: String?, _ details: String, _ state: String, _ start: Int) {
        gate.lock(); wanted = Shown(id: id, details: details, state: state, start: start); gate.unlock()
        wake.signal()
    }

    static func isId(_ id: String) -> Bool { id.range(of: "^[0-9]{17,20}$", options: .regularExpression) != nil }

    private var now: Shown { gate.lock(); defer { gate.unlock() }; return wanted }
    private func say(_ news: String) { if news != status { status = news; tell(news) } }
    private func rest(_ seconds: Double) {
        _ = wake.wait(timeout: .now() + seconds)
        while wake.wait(timeout: .now()) == .success {}
    }

    private func run() {
        while true {
            guard let id = now.id, Discord.isId(id) else { say(now.id == nil ? "off" : "none"); rest(3600); continue }
            if let socket = connect() {
                defer { closeSocket(socket) }
                do { try talk(socket, id); continue } catch {}
            }
            say("waiting")
            rest(15) // Discord may be started later
        }
    }

    private func connect() -> Int32? {
        for i in 0..<10 {
            guard var address = Discord.address((folder as NSString).appendingPathComponent("discord-ipc-\(i)")) else { return nil }
            let socket = Discord.socket()
            if withUnsafePointer(to: &address, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Foundation.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 { return socket }
            closeSocket(socket)
        }
        return nil
    }

    private func talk(_ socket: Int32, _ mine: String) throws {
        try Discord.write(socket, Discord.handshake, ["v": 1, "client_id": mine])
        if try Discord.read(socket).kind != Discord.frame { throw Problem("refused") } // an unknown ID, for one
        say("on")
        var last: Shown?
        while true {
            let next = now, shows = next.id == mine && !next.details.isEmpty
            if next != last {
                var activity: [String: Any] = ["details": Discord.fit(next.details), "timestamps": ["start": next.start]]
                if !next.state.isEmpty { activity["state"] = Discord.fit(next.state) }
                try Discord.write(socket, Discord.frame, ["cmd": "SET_ACTIVITY", "nonce": UUID().uuidString, "args": ["pid": Int(ProcessInfo.processInfo.processIdentifier), "activity": shows ? activity : NSNull()] as [String: Any]])
                var answer = try Discord.read(socket)
                while answer.kind == Discord.ping { try Discord.write(socket, Discord.pong, answer.body); answer = try Discord.read(socket) }
                if answer.kind == Discord.close { throw Problem("closed") }
                last = next
            }
            if !shows { return } // switched off, or another ID: this connection has said so
            rest(4) // Discord takes five changes in 20 seconds
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    private static func fit(_ text: String) -> String { text.count < 2 ? text + "  " : String(text.prefix(128)) } // what Discord accepts

    // ===[ Frames and sockets, also for the self test ]===

    static func write(_ socket: Int32, _ kind: Int, _ body: [String: Any]) throws { try write(socket, kind, JSONSerialization.data(withJSONObject: body)) }

    static func write(_ socket: Int32, _ kind: Int, _ body: Data) throws {
        var whole = Data()
        for number in [kind, body.count] { withUnsafeBytes(of: UInt32(number).littleEndian) { whole.append(contentsOf: $0) } }
        whole.append(body)
        var at = 0
        while at < whole.count {
            let sent = whole.withUnsafeBytes { Foundation.write(socket, $0.baseAddress! + at, $0.count - at) }
            if sent <= 0 { throw Problem("closed") }
            at += sent
        }
    }

    static func read(_ socket: Int32) throws -> (kind: Int, body: Data) {
        let head = [UInt8](try exactly(socket, 8)), number = { (at: Int) in (0..<4).reduce(0) { $0 | Int(head[at + $1]) << (8 * $1) } }
        if number(4) > 1 << 20 { throw Problem("not Discord") }
        return (number(0), try exactly(socket, number(4)))
    }

    private static func exactly(_ socket: Int32, _ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count), at = 0
        while at < count {
            let got = bytes.withUnsafeMutableBytes { Foundation.read(socket, $0.baseAddress! + at, count - at) }
            if got <= 0 { throw Problem("closed") }
            at += got
        }
        return Data(bytes)
    }

    static func socket() -> Int32 {
        let made = Foundation.socket(AF_UNIX, SOCK_STREAM, 0)
        var patience = timeval(tv_sec: 10, tv_usec: 0), yes: Int32 = 1
        for option in [SO_RCVTIMEO, SO_SNDTIMEO] { setsockopt(made, SOL_SOCKET, option, &patience, socklen_t(MemoryLayout<timeval>.size)) }
        setsockopt(made, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
        return made
    }

    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        if bytes.count >= MemoryLayout.size(ofValue: address.sun_path) { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }
}

private func closeSocket(_ socket: Int32) { close(socket) }
