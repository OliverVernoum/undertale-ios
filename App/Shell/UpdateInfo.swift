import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// The newest version in source.json, the file that AltStore and SideStore read too (made by tools/make_source.py for every build).
struct UpdateInfo: Decodable, Equatable {
    let version: String
    let buildVersion: String
    let downloadURL: URL
    let localizedDescription: String?

    private struct Source: Decodable {
        struct App: Decodable { let versions: [UpdateInfo] }
        let apps: [App]
    }

    /// Nil when the installed build is as new. Throws when the file cannot be read.
    static func newer(than build: Int, in data: Data) throws -> UpdateInfo? {
        let source = try JSONDecoder().decode(Source.self, from: data)
        guard let newest = source.apps.first?.versions.first, let number = Int(newest.buildVersion), number > build,
              newest.downloadURL.scheme == "https" else { return nil }
        return newest
    }

    /// Opens the sideloading app on this file. It signs it and installs it over this one; saves and imported games stay.
    func installLink(for scheme: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return downloadURL.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed)
            .flatMap { URL(string: "\(scheme)://install?url=\($0)") }
    }
}
