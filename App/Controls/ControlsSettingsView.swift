import SwiftUI

/// A Section: place it inside the shell's Form or List.
struct ControlsSettingsView: View {
    @State private var settings = ControlsSettings.load()
    @State private var confirmingReset = false

    var body: some View {
        Section("Controls") {
            Toggle("Touch controls", isOn: $settings.touchEnabled)
            VStack(alignment: .leading) {
                Text("Opacity \(percent(settings.opacity))%")
                Slider(value: $settings.opacity, in: ControlsSettings.opacityRange)
                    .accessibilityLabel("Touch control opacity")
            }
            VStack(alignment: .leading) {
                Text("Size \(percent(settings.size))%")
                Slider(value: $settings.size, in: ControlsSettings.sizeRange)
                    .accessibilityLabel("Touch control size")
            }
            Toggle("Hide when a controller is connected", isOn: $settings.hideWithController)
            Toggle("Haptic feedback", isOn: $settings.haptics)
            Button("Edit layout") {
                NotificationCenter.default.post(name: TouchControlsView.layoutDidRequestEdit, object: nil)
            }
            Button("Reset layout", role: .destructive) { confirmingReset = true }
                .confirmationDialog("Reset all control positions and sizes?",
                                    isPresented: $confirmingReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) { ControlsSettings.resetLayouts() }
                }
        }
        .onAppear { settings = ControlsSettings.load() }
        .onChange(of: settings) { _, new in new.save() }
    }

    private func percent(_ value: Double) -> Int { Int((value * 100).rounded()) }
}
