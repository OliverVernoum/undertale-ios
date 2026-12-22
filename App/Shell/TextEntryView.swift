import UIKit

/// Invisible first responder that brings up the keyboard. Typed characters wait here until the next
/// game step; Return is sent at once as a confirm press.
final class TextEntryView: UIView, UIKeyInput {
    private var pending: [UInt32] = []

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardType: UIKeyboardType = .asciiCapable
    var keyboardAppearance: UIKeyboardAppearance = .dark
    var returnKeyType: UIReturnKeyType = .done

    override var canBecomeFirstResponder: Bool { true }

    var hasText: Bool { true } // Keeps the delete key working: the game holds the text.

    func insertText(_ text: String) {
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                InputHub.shared.press(.confirm, source: "text")
                InputHub.shared.release(.confirm, source: "text") // the queue still gives one full step
            } else if (32...126).contains(scalar.value) {
                pending.append(scalar.value)
            }
        }
    }

    func deleteBackward() {
        pending.append(8)
    }

    /// The characters typed since the last call, in order.
    func take() -> [UInt32] {
        defer { pending.removeAll() }
        return pending
    }
}
