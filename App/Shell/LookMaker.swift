import OpenGLES
import SwiftUI

/// Makes the buttons, backgrounds and menu font from the player's own Undertale, once per imported game.
/// Builds with a game inside have them already (tools/game_art.py); without either the app uses its own art.
@MainActor
final class LookMaker: ObservableObject {
    static let shared = LookMaker()

    nonisolated static let folder = URL.applicationSupportDirectory.appendingPathComponent("Look", isDirectory: true)
    private static let doneKey = "look.madeFrom"
    /// Raise it when extras_look.c makes something new.
    private static let version = 2

    /// 0...1 while it runs.
    @Published private(set) var progress: Double?
    /// Changes with the pictures, so that every screen is drawn again.
    @Published private(set) var look = 0

    /// After an update file changed pictures.
    func redraw() { look += 1 }

    func makeIfNeeded() {
        let game = GameLibrary.dataWin
        guard progress == nil, !Art.isBundled, GameLibrary.shared.hasGame, !GameLibrary.shared.isImporting, !bs_is_running(),
              let size = try? game.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return }
        // Also set when it fails: the app then keeps its own art instead of trying at every start.
        let wanted = "\(Self.version) \(size)"
        guard UserDefaults.standard.string(forKey: Self.doneKey) != wanted else { return }
        progress = 0
        MenuMusic.shared.inGame = true // the engine needs the audio device
        Task {
            if await make(from: game) {
                Art.reload()
                Theme.reload()
                look += 1
            }
            UserDefaults.standard.set(wanted, forKey: Self.doneKey)
            progress = nil
            MenuMusic.shared.inGame = false
        }
    }

    /// The look of a build with a game inside is in place: do not make it again after an update.
    static func keptBuiltIn() {
        guard let size = try? GameLibrary.dataWin.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return }
        UserDefaults.standard.set("\(version) \(size)", forKey: doneKey)
    }

    private func make(from game: URL) async -> Bool {
        guard let scratch = try? DojoScratch.make() else { return false }
        defer { try? FileManager.default.removeItem(at: scratch) }
        let saves = scratch.appendingPathComponent("saves"), staged = scratch.appendingPathComponent("Look")
        guard (try? FileManager.default.createDirectory(at: staged, withIntermediateDirectories: false)) != nil else { return false }

        await untilActive()
        GL.makeCurrent()
        var framebuffer: GLuint = 0, renderbuffer: GLuint = 0
        glGenFramebuffers(1, &framebuffer)
        glGenRenderbuffers(1, &renderbuffer)
        defer {
            GL.makeCurrent()
            glDeleteFramebuffers(1, &framebuffer)
            glDeleteRenderbuffers(1, &renderbuffer)
        }
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), renderbuffer)
        glRenderbufferStorage(GLenum(GL_RENDERBUFFER), GLenum(GL_RGBA8), 640, 480)
        glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), renderbuffer)

        guard bs_look_start(game.path, saves.path, framebuffer, staged.path) else { return false }
        var percent: Int32 = 0
        while percent >= 0, percent < 100 {
            await untilActive()
            GL.makeCurrent()
            let end = CACurrentMediaTime() + 0.03
            repeat { percent = bs_look_step() } while percent >= 0 && percent < 100 && CACurrentMediaTime() < end
            progress = Double(max(0, percent)) / 100
            try? await Task.sleep(for: .milliseconds(5)) // lets the screen show it
        }
        await untilActive()
        GL.makeCurrent()
        bs_stop()
        guard percent == 100 else { return false }
        do {
            // Not made here, but kept from an earlier build.
            try? FileManager.default.copyItem(at: Self.folder.appendingPathComponent("game_title.ttf"), to: staged.appendingPathComponent("game_title.ttf"))
            try installFolder(staged, at: Self.folder)
            return true
        } catch {
            return false
        }
    }

    /// iOS stops an app that draws in the background.
    private func untilActive() async {
        while UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(200)) }
    }
}

/// Covers everything while the look is made: the engine can only run one game.
struct LookProgress: View {
    let progress: Double

    var body: some View {
        VStack(spacing: 16) {
            Heart()
            Text("Drawing the menus from your game…").font(Theme.font(.body)).multilineTextAlignment(.center)
            ProgressView(value: progress).tint(Color(Theme.orange)).frame(maxWidth: 260)
        }
        .padding()
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
    }
}
