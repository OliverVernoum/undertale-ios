import SwiftUI

struct PauseMenu: View {
    let isDojo: Bool
    let hasExtras: Bool
    /// Minutes since the game was started.
    let minutes: Int
    let resume: () -> Void
    let extras: () -> Void
    let settings: () -> Void
    let photo: () -> Void
    let restart: () -> Void
    let quit: () -> Void
    @State private var confirmingQuit = false

    // Explicit: the memberwise initializer would be private because of the property above.
    init(isDojo: Bool, hasExtras: Bool, minutes: Int, resume: @escaping () -> Void, extras: @escaping () -> Void,
         settings: @escaping () -> Void, photo: @escaping () -> Void, restart: @escaping () -> Void, quit: @escaping () -> Void) {
        self.isDojo = isDojo
        self.hasExtras = hasExtras
        self.minutes = minutes
        self.resume = resume
        self.extras = extras
        self.settings = settings
        self.photo = photo
        self.restart = restart
        self.quit = quit
    }

    var body: some View {
        PixelScreen(title: "PAUSED", background: Color.black.opacity(0.75)) {
            PixelBox {
                PixelButton(title: "Resume", detail: minutes > 0 ? "\(minutes) minute\(minutes == 1 ? "" : "s") this time" : nil, action: resume)
                if hasExtras { PixelButton(title: "Mods and extras", action: extras) }
                PixelButton(title: "Settings", action: settings)
                PixelButton(title: "Take a photo", action: photo)
                if isDojo {
                    PixelButton(title: "Restart battle", action: restart)
                    PixelButton(title: "Quit to Dojo") {
                        BrokenHeart.until = Date().addingTimeInterval(60)
                        quit()
                    }
                } else {
                    PixelButton(title: "Quit to home") { confirmingQuit = true }
                }
            }
        }
        .pixelDialog(isPresented: $confirmingQuit, message: "Quit to home? Progress since your last save will be lost.",
                     choices: [DialogChoice("Quit", action: quit), DialogChoice("Cancel")])
    }
}
