import AppKit
import ApplicationServices
import Carbon

/// Pastes into whatever app is in front by sending ⌘V.
///
/// Sending key events to other apps needs Accessibility permission. Without it
/// the picked item is still put on the clipboard and the user presses ⌘V.
enum Paster {
    /// Whether auto-paste is allowed. Calling this also makes macOS list the app
    /// under Privacy & Security → Accessibility (switched off), so users never
    /// have to add it with +.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
