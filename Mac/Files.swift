import Foundation
import UniformTypeIdentifiers
import WebKit

/// Gives the page its own files and the player's, from these folders only: launcher://host/path.
final class Files: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "launcher", page = "app.local"
    var folders: [String: [URL]] = [:]
    private let reader = Reader(), queue = DispatchQueue(label: "Files", qos: .userInitiated)
    private var asked: Set<ObjectIdentifier> = []

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task), request = task.request, folders = self.folders[request.url?.host ?? ""] ?? [], reader = self.reader
        asked.insert(id)
        queue.async {
            let answer = reader.answer(request, folders)
            DispatchQueue.main.async {
                guard self.asked.remove(id) != nil else { return } // the page does not want it any more
                task.didReceive(answer.0)
                task.didReceive(answer.1)
                task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { asked.remove(ObjectIdentifier(task)) }
}

final class Reader {
    private var song: (URL, Data)? // the last one, which is asked for in pieces

    /// The file at `path` if it is inside of `folder`, whatever dots and links say.
    static func inside(_ folder: URL, _ path: String) -> URL? {
        let file = folder.appendingPathComponent(path).resolvingSymlinksInPath()
        var isFolder: ObjCBool = false
        return file.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") && FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) && !isFolder.boolValue ? file : nil
    }

    private func content(_ file: URL) -> Data? {
        if let song = song, song.0 == file { return song.1 }
        guard let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        guard bytes.starts(with: Data("OggS".utf8)) else { return bytes }
        guard let wave = Reader.wave(bytes) else { return nil }
        if bytes.count > 100_000 { song = (file, wave) } // sounds are kept by the page
        return wave
    }

    static func wave(_ ogg: Data) -> Data? {
        var length = 0
        return ogg.withUnsafeBytes { wav_from_ogg($0.bindMemory(to: UInt8.self).baseAddress!, Int32($0.count), &length) }.map { Data(bytesNoCopy: $0, count: length, deallocator: .free) }
    }

    func answer(_ request: URLRequest, _ folders: [URL]) -> (HTTPURLResponse, Data) {
        let url = request.url!
        func answer(_ status: Int, _ body: Data = Data(), _ more: [String: String] = [:]) -> (HTTPURLResponse, Data) {
            let fields = ["Content-Length": "\(body.count)", "Access-Control-Allow-Origin": "\(Files.scheme)://\(Files.page)", "Cache-Control": "no-store"].merging(more) { $1 }
            return (HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!, body)
        }
        let path = url.path.hasSuffix(".ogg.wav") ? String(url.path.dropLast(4)) : url.path // see shim.js
        // A song may also lie beside the data instead of in mus/
        guard let file = [path, url.path.hasSuffix(".ogg.wav") ? (path as NSString).lastPathComponent : path].lazy.flatMap({ name in folders.compactMap { Reader.inside($0, name) } }).first, let whole = content(file) else { return answer(404) }
        let wave = whole.starts(with: Data("RIFF".utf8)), text = ["html", "css", "js", "json"].contains(file.pathExtension)
        let type = wave ? "audio/wav" : (UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream") + (text ? "; charset=utf-8" : "")
        // Players ask for pieces: "bytes=0-1", "bytes=100-"
        if let range = request.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes="), !range.contains(",") {
            let ends = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            guard ends.count == 2, let from = ends[0], from < whole.count else { return answer(416, Data(), ["Content-Range": "bytes */\(whole.count)"]) }
            let to = min(ends[1] ?? whole.count - 1, whole.count - 1)
            if to >= from { return answer(206, whole.subdata(in: from..<to + 1), ["Content-Type": type, "Accept-Ranges": "bytes", "Content-Range": "bytes \(from)-\(to)/\(whole.count)"]) }
        }
        return answer(200, whole, ["Content-Type": type, "Accept-Ranges": "bytes"])
    }
}
