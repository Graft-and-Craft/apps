import AppKit

/// One setting that macOS has but System Settings doesn't show.
/// Only settings found in macOS 27's own programs are here: many that web pages still list do nothing now
/// (showhidden, DSDontWriteUSBStores, NSNavPanelExpandedStateForSaveMode2).
struct Switch: Identifiable {
    enum Restart: String {
        case dock = "Dock", finder = "Finder", systemUI = "SystemUIServer", apps, login
        var note: String {
            switch self {
            case .dock: return "The Dock restarts for a second."
            case .finder: return "Finder restarts for a second."
            case .systemUI: return "Works at once."
            case .apps: return "Works in apps you open from now on."
            case .login: return "Works after you log out and in."
            }
        }
    }
    enum How {
        /// Writes these values; off puts back what was there before.
        case defaults([(domain: String, key: String, on: Any)], thisMacOnly: Bool = false)
        /// Adds these keys to ~/Library/KeyBindings/DefaultKeyBinding.dict.
        case keys([String: String])
    }
    let id: String
    let group: String
    let title: String
    let detail: String
    let how: How
    let restart: Restart
}

extension Switch {
    static let global = "NSGlobalDomain"
    private static let home = "\u{F729}", end = "\u{F72B}"

    static let all: [Switch] = [
        Switch(id: "home-end", group: "Keyboard", title: "Home and End go to the start and end of the line",
               detail: "As on Windows and Linux. With Shift they select, with Control they go to the top and bottom.",
               how: .keys([home: "moveToBeginningOfLine:", end: "moveToEndOfLine:", "$" + home: "moveToBeginningOfLineAndModifySelection:", "$" + end: "moveToEndOfLineAndModifySelection:",
                           "^" + home: "moveToBeginningOfDocument:", "^" + end: "moveToEndOfDocument:", "^$" + home: "moveToBeginningOfDocumentAndModifySelection:", "^$" + end: "moveToEndOfDocumentAndModifySelection:"]), restart: .apps),
        Switch(id: "press-hold", group: "Keyboard", title: "Holding a key repeats it", detail: "Holding e types eeeee and no longer offers é, è and ê.",
               how: .defaults([(global, "ApplePressAndHoldEnabled", false)]), restart: .apps),
        Switch(id: "key-repeat", group: "Keyboard", title: "Repeat keys faster than the slider allows", detail: "Sets the wait to 225 ms and the repeat to 15 ms.",
               how: .defaults([(global, "KeyRepeat", 1), (global, "InitialKeyRepeat", 15)]), restart: .login),

        Switch(id: "dock-delay", group: "Dock", title: "Show a hidden Dock without the wait", detail: "For a Dock that hides itself: it appears as soon as the pointer reaches the edge.",
               how: .defaults([("com.apple.dock", "autohide-delay", 0.0), ("com.apple.dock", "autohide-time-modifier", 0.25)]), restart: .dock),
        Switch(id: "dock-open-only", group: "Dock", title: "Show only open apps in the Dock", detail: "Hides the icons you've kept there. They come back when you switch this off.",
               how: .defaults([("com.apple.dock", "static-only", true)]), restart: .dock),

        Switch(id: "finder-hidden", group: "Finder", title: "Show hidden files", detail: "Files and folders whose names start with a dot, and the Library folder.",
               how: .defaults([("com.apple.finder", "AppleShowAllFiles", true)]), restart: .finder),
        Switch(id: "finder-path", group: "Finder", title: "Show the full path in window titles", detail: "Like /Users/sam/Documents/Taxes.",
               how: .defaults([("com.apple.finder", "_FXShowPosixPathInTitle", true)]), restart: .finder),
        Switch(id: "finder-quit", group: "Finder", title: "Let Finder quit", detail: "Adds Quit to the Finder menu. Quitting also hides the desktop icons.",
               how: .defaults([("com.apple.finder", "QuitMenuItem", true)]), restart: .finder),
        Switch(id: "ds-network", group: "Finder", title: "No .DS_Store files on network folders", detail: "Finder leaves one in every folder it shows, which others then see.",
               how: .defaults([("com.apple.desktopservices", "DSDontWriteNetworkStores", true)]), restart: .login),

        Switch(id: "save-panel", group: "Saving", title: "Open Save windows in full", detail: "With the folder list, so you don't have to click the arrow each time.",
               how: .defaults([(global, "NSNavPanelExpandedStateForSaveMode", true)]), restart: .apps),
        Switch(id: "save-local", group: "Saving", title: "Suggest this Mac, not iCloud, for new documents", detail: "Changes the folder that a Save window starts in.",
               how: .defaults([(global, "NSDocumentSaveNewDocumentsToCloud", false)]), restart: .apps),

        Switch(id: "shot-shadow", group: "Screenshots", title: "Window screenshots without the shadow", detail: "For Command-Shift-4, then Space.",
               how: .defaults([("com.apple.screencapture", "disable-shadow", true)]), restart: .systemUI),
        Switch(id: "shot-jpg", group: "Screenshots", title: "Save screenshots as JPEG", detail: "Smaller files than PNG, with slightly less sharp text.",
               how: .defaults([("com.apple.screencapture", "type", "jpg")]), restart: .systemUI),

        Switch(id: "photos-plug", group: "Devices", title: "Don't open Photos when a phone or camera is plugged in", detail: "You can still open Photos and import by hand.",
               how: .defaults([("com.apple.ImageCapture", "disableHotPlug", true)], thisMacOnly: true), restart: .apps),
        Switch(id: "tm-ask", group: "Devices", title: "Don't offer new disks for Time Machine", detail: "No more question each time you plug in a disk.",
               how: .defaults([("com.apple.TimeMachine", "DoNotOfferNewDisksForBackup", true)]), restart: .apps),
    ]
}

/// Reads and writes the settings, and remembers what each was before, so off means exactly as it was.
@MainActor
final class SwitchModel: ObservableObject {
    @Published private(set) var on: Set<String> = []
    @Published private(set) var problem: String?
    @Published var search = ""
    /// Switched in this session and not in effect until logging out.
    @Published private(set) var needsLogin: Set<String> = []

    private let home: URL
    private let prefix: String
    private let memory: UserDefaults
    private let restart: @MainActor (Switch.Restart) -> Void

    /// `prefix` sends every domain to a private one, for tests.
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, prefix: String = "", memory: UserDefaults = .standard, restart: @escaping @MainActor (Switch.Restart) -> Void = SwitchModel.restartForReal) {
        self.home = home
        self.prefix = prefix
        self.memory = memory
        self.restart = restart
        refresh()
    }

    static func restartForReal(_ what: Switch.Restart) {
        guard what == .dock || what == .finder || what == .systemUI else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = [what.rawValue]
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    var groups: [(name: String, switches: [Switch])] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = Switch.all.filter { word.isEmpty || [$0.title, $0.detail, $0.group].contains { $0.lowercased().contains(word) } }
        return shown.reduce(into: []) { out, s in
            if out.last?.name == s.group { out[out.count - 1].switches.append(s) } else { out.append((s.group, [s])) }
        }
    }

    func refresh() { on = Set(Switch.all.filter(isOn).map(\.id)) }

    // MARK: Values

    private func names(_ domain: String, _ thisMac: Bool) -> (app: CFString, host: CFString) {
        let app: CFString = prefix.isEmpty ? (domain == Switch.global ? kCFPreferencesAnyApplication : domain as CFString) : (prefix + domain) as CFString
        return (app, thisMac ? kCFPreferencesCurrentHost : kCFPreferencesAnyHost)
    }

    func value(_ domain: String, _ key: String, thisMac: Bool = false) -> Any? {
        let n = names(domain, thisMac)
        CFPreferencesSynchronize(n.app, kCFPreferencesCurrentUser, n.host)
        return CFPreferencesCopyValue(key as CFString, n.app, kCFPreferencesCurrentUser, n.host)
    }

    private func write(_ value: Any?, _ domain: String, _ key: String, _ thisMac: Bool) -> Bool {
        let n = names(domain, thisMac)
        CFPreferencesSetValue(key as CFString, value as CFPropertyList?, n.app, kCFPreferencesCurrentUser, n.host)
        return CFPreferencesSynchronize(n.app, kCFPreferencesCurrentUser, n.host)
    }

    private func same(_ a: Any?, _ b: Any?) -> Bool {
        if a == nil || b == nil { return a == nil && b == nil }
        return (a as AnyObject).isEqual(b as AnyObject)
    }

    private var keyFile: URL { home.appendingPathComponent("Library/KeyBindings/DefaultKeyBinding.dict") }

    /// nil when the file is there but can't be read, so it's never overwritten.
    private func keyBindings() -> [String: Any]? {
        guard let data = try? Data(contentsOf: keyFile) else { return FileManager.default.fileExists(atPath: keyFile.path) ? nil : [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    func isOn(_ s: Switch) -> Bool {
        switch s.how {
        case let .defaults(values, thisMac): return values.allSatisfy { same(value($0.domain, $0.key, thisMac: thisMac), $0.on) }
        case let .keys(keys): let now = keyBindings() ?? [:]; return keys.allSatisfy { now[$0.key] as? String == $0.value }
        }
    }

    // MARK: Switching

    func set(_ s: Switch, _ turnOn: Bool) {
        problem = nil
        guard turnOn != isOn(s) else { return refresh() }
        switch s.how {
        case let .defaults(values, thisMac):
            var before = memory.dictionary(forKey: "before.\(s.id)") ?? [:]
            for v in values {
                if turnOn { before[v.key] = value(v.domain, v.key, thisMac: thisMac) }   // absent stays absent
                // Never "put back" the very value being switched off.
                let old = same(before[v.key], v.on) ? nil : before[v.key]
                if !write(turnOn ? v.on : old, v.domain, v.key, thisMac) { problem = "macOS didn't save this setting. A profile from your work or school may control it." }
            }
            turnOn ? memory.set(before, forKey: "before.\(s.id)") : memory.removeObject(forKey: "before.\(s.id)")
        case let .keys(keys):
            guard var now = keyBindings() else {
                problem = "~/Library/KeyBindings/DefaultKeyBinding.dict is there but isn't a valid list, so it was left as it is."
                return
            }
            var before = memory.dictionary(forKey: "before.\(s.id)") ?? [:]
            for (key, action) in keys {
                if turnOn { before[key] = now[key]; now[key] = action } else { now[key] = before[key] }
            }
            do {
                let files = FileManager.default
                if now.isEmpty {
                    try files.removeItem(at: keyFile)
                } else {
                    try files.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try PropertyListSerialization.data(fromPropertyList: now, format: .xml, options: 0).write(to: keyFile, options: .atomic)
                }
                turnOn ? memory.set(before, forKey: "before.\(s.id)") : memory.removeObject(forKey: "before.\(s.id)")
            } catch { problem = "Couldn't save the keyboard file: \(error.localizedDescription)" }
        }
        refresh()
        if s.restart == .login { if needsLogin.remove(s.id) == nil { needsLogin.insert(s.id) } }
        if problem == nil { restart(s.restart) }
    }

    /// Everything as it was before HiddenSwitches changed it.
    func undoAll() {
        for s in Switch.all where memory.object(forKey: "before.\(s.id)") != nil && isOn(s) { set(s, false) }
    }
    var changed: Int { Switch.all.filter { on.contains($0.id) && memory.object(forKey: "before.\($0.id)") != nil }.count }
}
