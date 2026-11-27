import AppKit
import Carbon

/// The key combination that opens the strip from any app. Saved in preferences;
/// ⌃⌘Z unless the user picks another in Settings.
///
/// Carbon hotkeys match the physical key (`keyCode`), so the label is worked out
/// from the current keyboard layout: on a non-US layout it shows the letter that
/// key types there.
struct Shortcut: Equatable {
    var keyCode: UInt32
    /// Carbon modifier flags: `cmdKey`, `controlKey`, `optionKey`, `shiftKey`.
    var carbonModifiers: UInt32

    static let `default` = Shortcut(keyCode: UInt32(kVK_ANSI_Z), carbonModifiers: UInt32(cmdKey | controlKey))
    static let defaultsKey = "openShortcut"

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    /// The combination in a key press (used by the Settings recorder).
    init(event: NSEvent) {
        let flags = event.modifierFlags
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
    }

    /// Needs ⌃ or ⌥. A bare key or ⇧ plus a key would fire while typing, and a
    /// global ⌘-only shortcut (⌘C, ⌘Q, ⌘W…) would take that command away from every app.
    var isAllowed: Bool {
        carbonModifiers & UInt32(controlKey | optionKey) != 0
    }

    /// e.g. "⌃⌘Z", modifiers in the order macOS menus use.
    var label: String {
        var text = ""
        if carbonModifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + Self.keyName(keyCode)
    }

    // MARK: Saving

    /// The saved shortcut, or the default when none is saved or the saved one is unusable.
    static func load(from defaults: UserDefaults = .standard) -> Shortcut {
        guard let saved = defaults.dictionary(forKey: defaultsKey),
              let key = saved["keyCode"] as? Int, let mods = saved["modifiers"] as? Int,
              key >= 0, mods >= 0
        else { return .default }
        let shortcut = Shortcut(keyCode: UInt32(key), carbonModifiers: UInt32(mods))
        return shortcut.isAllowed ? shortcut : .default
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(["keyCode": Int(keyCode), "modifiers": Int(carbonModifiers)], forKey: Self.defaultsKey)
    }

    // MARK: Key names

    private static let specialKeys: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓",
        kVK_UpArrow: "↑", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// The key's name: a symbol for special keys, otherwise what it types on the current layout.
    static func keyName(_ keyCode: UInt32) -> String {
        if let name = specialKeys[Int(keyCode)] { return name }
        return layoutCharacter(keyCode)?.uppercased() ?? "Key \(keyCode)"
    }

    /// The character a key types on the current keyboard layout, without modifiers.
    private static func layoutCharacter(_ keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// The current shortcut, shared by everything that shows it (strip hints,
/// menus, setup and settings windows) so they all update when it changes.
@MainActor
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()

    @Published private(set) var current = Shortcut.load()

    func set(_ shortcut: Shortcut) {
        current = shortcut
        shortcut.save()
    }
}
