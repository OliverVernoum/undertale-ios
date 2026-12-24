import SwiftUI
import UniformTypeIdentifiers

/// Shown first when DELTARUNE is there: two framed windows over one scene.
struct ChooserView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PixelScreen(title: "GAMES", scene: .cave) {
            ForEach(Game.allCases, id: \.self) { game in
                PixelButton(title: game.name, detail: game == Game.last ? "Last played" : nil,
                            selected: game == Game.last, large: true) { model.open(game) }
                    .background(Color.black.opacity(0.7))
            }
        }
    }
}

struct DeltaruneHomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: GameLibrary
    @State private var pickingFolder = false
    @State private var pickingMusic = false
    @State private var showSaves = false
    @State private var showAwards = false

    var body: some View {
        // Always passed: the screen keeps the first closure it sees for the controller.
        PixelScreen(title: "DELTARUNE", backTitle: "Games", back: back, scene: .forge) {
            PixelBox {
                if library.has(.deltarune) {
                    PixelButton(title: "Play", icon: "icon_play") { model.screen = .playing }
                        .disabled(library.isImporting)
                } else {
                    Text("This needs your own copy of DELTARUNE. Copy the whole Windows game folder to Files, then import it here.")
                        .font(Theme.font(.body))
                }
                if library.has(.deltarune) {
                    PixelButton(title: "Battle Dojo", icon: "icon_dojo") { model.screen = .dojo }
                        .disabled(library.isImporting)
                }
                PixelButton(title: "Settings", icon: "icon_settings") { model.showSettings = true }
                    .disabled(library.isImporting)
                PixelButton(title: "Saves", icon: "icon_saves") { showSaves = true }
                    .disabled(library.isImporting)
                PixelButton(title: "Achievements") { showAwards = true }
                    .disabled(library.isImporting)
                if let progress = library.progress {
                    Text("Copying… \(Int(progress * 100))%").font(Theme.font(.body))
                    ProgressView(value: progress).tint(Color(Theme.orange))
                    PixelButton(title: "Cancel import") { library.cancelImport() }
                } else {
                    PixelButton(title: library.hasImportedDeltarune ? "Re-import game folder" : "Import game folder") {
                        pickingMusic = false
                        pickingFolder = true
                    }
                    .disabled(library.isImporting)
                    if library.missingSongs {
                        PixelButton(title: "Add music folder", detail: "Music is missing") {
                            pickingMusic = true
                            pickingFolder = true
                        }
                        .disabled(library.isImporting)
                    }
                }
            }
        }
        .pixelDialog(isPresented: Binding(
            get: { library.message != nil && !model.showSettings },
            set: { if !$0 { library.message = nil } }
        ), message: library.message ?? "", choices: [DialogChoice("OK")])
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): library.importDeltarune(from: url, musicOnly: pickingMusic)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .sheet(isPresented: $showSaves) { SavesView(game: .deltarune) }
        .background(Color.clear.sheet(isPresented: $showAwards) { AwardsView(game: .deltarune) })
    }

    private func back() {
        guard !library.isImporting else { return }
        if library.has(.deltarune) { model.screen = .chooser } else { model.open(.undertale) }
    }
}
