import SwiftUI

struct ControlsSettingsView: View {
    let back: () -> Void
    @State private var settings = ControlsSettings.load()
    @State private var confirmingReset = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        PixelScreen(title: "CONTROLS", back: back, scene: .snow) {
            PixelBox(header: "Touch") {
                PixelToggle(title: "Touch controls", isOn: $settings.touchEnabled)
                PixelPicker(title: "Movement",
                            selection: Binding(get: { settings.style.rawValue },
                                               set: { settings.style = ControlsSettings.Style(rawValue: $0) ?? .dpad }),
                            options: [(value: 0, name: "D-pad"), (value: 1, name: "Joystick"),
                                      (value: 2, name: "Floating joystick")])
                PixelPicker(title: "Portrait look", selection: $settings.portraitLook,
                            options: ControlsSettings.portraitLooks)
                PixelSlider(title: "Opacity (not in the portrait look)", value: $settings.opacity, range: ControlsSettings.opacityRange)
                PixelSlider(title: "Size", value: $settings.size, range: ControlsSettings.sizeRange)
                PixelToggle(title: "Tap the game's menus", note: "Tap a choice to pick it, beside it to go back. Hold and slide to look before you let go. Swipe to turn a page. Elsewhere a tap talks and reads on.",
                            isOn: $settings.touchMenus)
                PixelToggle(title: "Buzz when I press", isOn: $settings.haptics)
                PixelToggle(title: "Buzz on hits", note: "Taken and landed.", isOn: $settings.hitHaptics)
                PixelButton(title: "Edit layout") {
                    NotificationCenter.default.post(name: TouchControlsView.layoutDidRequestEdit, object: nil)
                }
                PixelButton(title: "Reset layout") { confirmingReset = true }
            }
            PixelBox(header: "Fast-forward", footer: "Hold the >> button, R1 or R2 on a controller, or Tab on a keyboard.") {
                PixelToggle(title: "Tap instead of hold", note: "One press starts it, the next ends it.", isOn: $settings.fastTap)
                PixelToggle(title: "Show the button", isOn: $settings.fastButton)
                PixelPicker(title: "Speed", selection: $settings.fastSpeed, options: (2...4).map { (value: $0, name: "\($0)x") })
                PixelToggle(title: "Speed up music too", note: "Keeps scenes that follow the music in step.", isOn: $settings.fastMusic)
            }
            PixelBox(header: "Controller",
                     footer: "Right stick moves the red half in Mad Mew Mew's fight. The options button pauses. In the menus A always chooses and B goes back.") {
                PixelToggle(title: "Hide touch controls when one is connected", isOn: $settings.hideWithController)
                ForEach(PadAction.buttons.indices, id: \.self) { i in
                    PixelPicker(title: "Button \(PadAction.buttons[i])", selection: $settings.buttons[i], options: PadAction.names)
                }
            }
        }
        .pixelDialog(isPresented: $confirmingReset, message: "Reset all control positions and sizes?",
                     choices: [DialogChoice("Reset") { ControlsSettings.resetLayouts() }, DialogChoice("Cancel")])
        .onAppear { settings = ControlsSettings.load() }
        .onChange(of: settings) { _, new in new.save() }
    }
}
