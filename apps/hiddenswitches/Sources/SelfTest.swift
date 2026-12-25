import AppKit

/// `HiddenSwitches --selftest`: turns every switch on and off in private settings and a temporary home folder,
/// and proves Home and End in a real text field. The person's own settings aren't touched.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.hiddenswitches")
        let name = "app.graftandcraft.hiddenswitches.selftest"
        let memory = UserDefaults(suiteName: name)!
        let domains = Set(Switch.all.flatMap { s -> [String] in if case let .defaults(v, _) = s.how { return v.map(\.domain) } else { return [] } })
        @MainActor func clear() {
            memory.removePersistentDomain(forName: name)
            for d in domains { UserDefaults().removePersistentDomain(forName: "\(name).\(d)") }
        }
        clear()
        defer { clear() }
        t.equal("no two switches share an id", Set(Switch.all.map(\.id)).count, Switch.all.count)
        t.inTempFolder { home in
            var restarted: [Switch.Restart] = []
            let model = SwitchModel(home: home, prefix: name + ".", memory: memory, restart: { restarted.append($0) })
            t.check("everything starts off", model.on.isEmpty)
            for s in Switch.all {
                model.set(s, true)
                let on = model.isOn(s)
                model.set(s, false)
                t.check("\(s.id) goes on and off", on && !model.isOn(s) && model.problem == nil, model.problem ?? "")
            }
            t.check("the Dock and Finder restart when needed", restarted.contains(.dock) && restarted.contains(.finder))
            if case let .defaults(values, thisMac) = Switch.all.first(where: { $0.id == "photos-plug" })!.how {
                t.check("off leaves no trace", model.value(values[0].domain, values[0].key, thisMac: thisMac) == nil)
            }

            // Off puts back what the person had, not Apple's default.
            let dock = Switch.all.first { $0.id == "dock-delay" }!
            CFPreferencesSetValue("autohide-delay" as CFString, 0.7 as CFNumber, "\(name).com.apple.dock" as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            model.set(dock, true)
            t.equal("turns the delay off", model.value("com.apple.dock", "autohide-delay") as? Double ?? -1, 0)
            let again = SwitchModel(home: home, prefix: name + ".", memory: memory, restart: { _ in })
            t.check("still knows after a restart", again.on.contains("dock-delay") && again.changed == 1)
            again.set(dock, false)
            t.equal("off puts back your own value", again.value("com.apple.dock", "autohide-delay") as? Double ?? -1, 0.7)

            // The keyboard file: other people's shortcuts in it stay.
            let keys = Switch.all.first { $0.id == "home-end" }!
            let file = home.appendingPathComponent("Library/KeyBindings/DefaultKeyBinding.dict")
            t.check("no keyboard file is left behind", !FileManager.default.fileExists(atPath: file.path))
            t.equal("before: Home doesn't move", child(home), "11 11")
            try "{ \"^k\" = \"deleteToEndOfLine:\"; }".write(to: file, atomically: true, encoding: .utf8)
            again.set(keys, true)
            t.equal("after: Home goes to the start of the line, End to its end", child(home), "6 11")
            again.set(keys, false)
            let left = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: String]
            t.equal("your own shortcuts stay", left ?? [:], ["^k": "deleteToEndOfLine:"])
            try "not a list {{{".write(to: file, atomically: true, encoding: .utf8)
            again.set(keys, true)
            t.check("a damaged file is left alone", again.problem != nil && (try? String(contentsOf: file, encoding: .utf8)) == "not a list {{{")
            try FileManager.default.removeItem(at: file)

            // The window.
            let window = t.open(SwitchView(model: again), size: CGSize(width: 620, height: 1700))
            again.set(Switch.all[1], false)
            t.press("Show hidden files", in: window)
            t.check("a click turns it on", again.on.contains("finder-hidden"))
            t.press("Save screenshots as JPEG", in: window)
            t.equal("the footer counts them", again.changed, 2)
            t.press("Undo All", in: window)
            t.check("Undo All puts everything back", again.on.isEmpty && again.value("com.apple.finder", "AppleShowAllFiles") == nil)
            again.search = "screenshot"
            t.equal("search finds switches", again.groups.map(\.name), ["Screenshots"])
            window.close()
        }
        return t.finish()
    }

    /// Runs this program with the temporary folder as its home, where AppKit reads the keyboard file at start.
    private static func child(_ home: URL) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = ["--try-home-end", home.appendingPathComponent("out.txt").path]
        p.environment = ProcessInfo.processInfo.environment.merging(["CFFIXED_USER_HOME": home.path, "HOME": home.path]) { $1 }
        try? p.run()
        p.waitUntilExit()
        return (try? String(contentsOf: home.appendingPathComponent("out.txt"), encoding: .utf8)) ?? "nothing"
    }

    /// Presses Home, then End, in a text field with two lines, and writes where the cursor went.
    nonisolated static func tryHomeEnd(_ out: String) -> Never {
        MainActor.assumeIsolated {
            _ = NSApplication.shared
            let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            let field = NSTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
            window.contentView = field
            field.string = "first\nlast!"
            field.setSelectedRange(NSRange(location: 11, length: 0))
            @MainActor func press(_ key: String, _ code: UInt16) -> Int {
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                         characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
                field.interpretKeyEvents([e])
                return field.selectedRange().location
            }
            let home = press("\u{F729}", 115), end = press("\u{F72B}", 119)
            try? "\(home) \(end)".write(toFile: out, atomically: true, encoding: .utf8)
            exit(0)
        }
    }
}
