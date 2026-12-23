import SwiftUI

/// Who made what. The engine's licence (AGPL) asks for the source link and the licence texts.
struct AboutView: View {
    let back: () -> Void
    /// Set in Info.plist once the source is public.
    private let source = (Bundle.main.object(forInfoDictionaryKey: "SourceURL") as? String).flatMap(URL.init(string:))
    private let licences = Bundle.main.url(forResource: "licences", withExtension: "txt", subdirectory: "Bundled")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "The licence texts are missing from this build."

    var body: some View {
        PixelScreen(title: "ABOUT", back: back, scene: .cave) {
            PixelBox {
                Text("An unofficial fan project, not made or endorsed by Toby Fox. It comes without any game files: you need your own copies of the games. UNDERTALE and DELTARUNE belong to Toby Fox.")
                Text("It runs on Butterscotch, a free GameMaker engine. The app and the engine are free software under the GNU AGPL 3, without any warranty.")
                if let source { Link("Source code", destination: source).foregroundStyle(Color(Theme.orange)) }
            }
            PixelBox(header: "Licences") {
                LazyVStack(alignment: .leading, spacing: 10) {
                    let parts = licences.components(separatedBy: "\n\n")
                    ForEach(parts.indices, id: \.self) { Text(parts[$0]) }
                }
                .font(.footnote.monospaced())
            }
        }
        .font(Theme.font(.body))
    }
}
