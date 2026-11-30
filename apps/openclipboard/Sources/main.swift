import AppKit
import Carbon

/// Whether OpenClipboard shows in the Dock (and ⌘⇥). On unless the user turns it off
/// in the menu-bar menu.
enum DockSetting {
    static let key = "showInDock"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static var policy: NSApplication.ActivationPolicy { isOn ? .regular : .accessory }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// `--demo` swaps in a made-up history (see Demo); the real library is never opened.
    private let store = Demo.isOn ? Demo.makeStore() : ClipboardStore()
    private var demoQuit: DispatchSourceSignal?
    private lazy var strip = StripController(store: store)
    private let setup = SetupWindowController()
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?


    func applicationDidFinishLaunching(_ notification: Notification) {
        // `open -n "OpenClipboard.app" --args --report-access <file>` writes whether
        // this build has Accessibility, then quits. Launch it with `open` so macOS
        // checks this app, not the terminal that started it.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--report-access"), i + 1 < args.count {
            try? "accessibility=\(Paster.isTrusted)\n".write(toFile: args[i + 1], atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
            return
        }

        if Demo.isOn {
            showDemo()
            return
        }

        store.start()

        register(ShortcutStore.shared.current)
        strip.shortcutHooks = StripController.ShortcutHooks(
            apply: { [weak self] shortcut in self?.register(shortcut) ?? false },
            suspend: { [weak self] in self?.hotKey = nil },
            resume: { [weak self] in _ = self.map { $0.register(ShortcutStore.shared.current) } })

        CraftKit.shared.start()
        setUpStatusItem()
        setUpMainMenu()

        // Lets scripts (Shortcuts, Raycast, a test) toggle the strip the same way the hotkey does.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("app.graftandcraft.openclipboard.toggle"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.strip.toggle() }
        }

        // There is no Dock icon, so launching must show something, or opening the
        // app from Spotlight looks like nothing happened: the setup window while
        // auto-paste is off, otherwise the strip.
        if !setup.showIfNeeded() {
            strip.show(activating: true)
        }
    }

    /// Registers `shortcut` as the global hotkey and saves it as the current one.
    /// Call with no hotkey registered (at launch, or after `suspend`), or
    /// re-registering the same combination fails.
    /// - Returns: `false` when macOS refuses the combination; nothing is saved then.
    @discardableResult
    private func register(_ shortcut: Shortcut) -> Bool {
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in
            MainActor.assumeIsolated { self?.strip.toggle() }
        }
        guard hotKey != nil else {
            NSLog("OpenClipboard: could not register \(shortcut.label); another app may own it")
            return false
        }
        ShortcutStore.shared.set(shortcut)
        return true
    }

    /// The demo shows the strip and nothing else: no hotkey, no menu-bar item, no updates, no
    /// clipboard watching. With `--demo-shot <file>` it draws the strip into that PNG and quits
    /// (`./gc screenshot`); otherwise quit it with SIGTERM. Either way its temp history is removed.
    private func showDemo() {
        strip.show()
        let directory = store.directory
        if let shot = Demo.shotPath {
            let backdrop = Demo.backdrop(behind: strip.demoWindow)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [strip] in
                let ok = Demo.capture([strip.demoWindow, backdrop], to: shot)
                try? FileManager.default.removeItem(at: directory)
                exit(ok ? 0 : 1)
            }
            return
        }
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            try? FileManager.default.removeItem(at: directory)
            exit(0)
        }
        source.resume()
        demoQuit = source
    }

    /// Opening the app again (Spotlight, Finder) while it is running shows the strip.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        strip.show(activating: true)
        return false
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "OpenClipboard")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let boards = store.pinboards.count
        let header = NSMenuItem(
            title: "\(store.items(in: nil).count) copies · \(boards) pinboard\(boards == 1 ? "" : "s")",
            action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if hotKey == nil {
            let warn = NSMenuItem(title: "⚠︎ \(ShortcutStore.shared.current.label) is taken by another app", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        menu.addItem(action("Show Clipboard Strip   \(ShortcutStore.shared.current.label)", #selector(showStrip)))
        menu.addItem(action("Change Shortcut…", #selector(changeShortcut)))
        let pause = action(store.isPaused ? "Resume Recording" : "Pause Recording", #selector(togglePause))
        menu.addItem(pause)
        menu.addItem(.separator())

        if Paster.isTrusted {
            let ok = NSMenuItem(title: "Auto-paste: on", action: nil, keyEquivalent: "")
            ok.isEnabled = false
            menu.addItem(ok)
        } else {
            menu.addItem(action("Auto-paste: off — Set Up…", #selector(setUpAutoPaste)))
        }
        menu.addItem(excludedAppsItem())
        let dock = action("Show in Dock", #selector(toggleDock))
        dock.state = DockSetting.isOn ? .on : .off
        menu.addItem(dock)
        menu.addItem(action("Clear History…", #selector(clearHistory)))
        menu.addItem(.separator())
        for item in CraftKit.shared.menuItems() { menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(action("Quit OpenClipboard", #selector(quit), key: "q"))
    }

    /// "Don't Record From ▸": the app that was in front (one click to exclude it),
    /// then every excluded app (click to record it again).
    private func excludedAppsItem() -> NSMenuItem {
        let submenu = NSMenu()
        let front = NSWorkspace.shared.frontmostApplication
        if let front, let id = front.bundleIdentifier, id != Bundle.main.bundleIdentifier,
           !store.excludedApps.contains(id) {
            let item = action("Add \(front.localizedName ?? id)", #selector(excludeApp(_:)))
            item.representedObject = id
            submenu.addItem(item)
            submenu.addItem(.separator())
        }
        let names = store.excludedApps.map { ($0, MediaCache.appName(bundleID: $0)) }.sorted { $0.1 < $1.1 }
        for (id, name) in names {
            let item = action(name, #selector(includeApp(_:)))
            item.state = .on
            item.representedObject = id
            item.toolTip = "Click to record copies from \(name) again"
            submenu.addItem(item)
        }
        if names.isEmpty {
            let none = NSMenuItem(title: "No apps excluded", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        let parent = NSMenuItem(title: "Don't Record From", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }

    @objc private func excludeApp(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { store.exclude(bundleID: id) }
    }

    @objc private func includeApp(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { store.include(bundleID: id) }
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showStrip() { strip.show() }

    @objc private func togglePause() { store.isPaused.toggle() }

    @objc private func setUpAutoPaste() { setup.show() }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear all \(store.items(in: nil).count) copies from history?"
        alert.informativeText = "Pinboards are kept. This can't be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { store.clearHistory() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// Opens the strip with its shortcut recorder already listening.
    @objc private func changeShortcut() {
        strip.show(activating: true)
        strip.startRecordingShortcut()
    }

    /// Adds or removes the Dock icon straight away; the choice is remembered.
    @objc private func toggleDock() {
        UserDefaults.standard.set(!DockSetting.isOn, forKey: DockSetting.key)
        NSApp.setActivationPolicy(DockSetting.policy)
    }

    /// The menu bar shown while OpenClipboard is the active app, which only
    /// happens with the Dock icon on or the setup window open.
    private func setUpMainMenu() {
        let appMenu = NSMenu()
        appMenu.addItem(action("Show Clipboard Strip", #selector(showStrip)))
        appMenu.addItem(action("Change Shortcut…", #selector(changeShortcut), key: ","))
        if CraftKit.shared.isAvailable {
            let check = NSMenuItem(title: "Check for Updates…", action: #selector(CraftKit.checkForUpdates(_:)), keyEquivalent: "")
            check.target = CraftKit.shared
            appMenu.addItem(check)
        }
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide OpenClipboard", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(action("Quit OpenClipboard", #selector(quit), key: "q"))
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }
}

MainActor.assumeIsolated {
    // Runs before the app's own store exists, so it never touches the real library.
    if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(Demo.isOn ? .accessory : DockSetting.policy)
    app.run()
}
