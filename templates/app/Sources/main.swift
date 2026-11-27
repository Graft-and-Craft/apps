import AppKit

/// {{NAME}}: a Graft & Craft app, built for the request in thread {{THREAD}}.
///
/// It starts as a menu-bar app with the shared Graft & Craft menu section (version, updates,
/// What's New, Suggest a Feature). Put the app's own work in new files under Sources/ and its
/// own menu items in `AppMenu.items()`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        CraftKit.shared.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "{{NAME}}")
        item.menu = AppMenu.build(kit: CraftKit.shared)
        statusItem = item
    }
}

@MainActor
enum AppMenu {
    /// The app's own menu items. Replace the placeholder with the real ones.
    static func items() -> [NSMenuItem] {
        let hello = NSMenuItem(title: "{{NAME}} is running", action: nil, keyEquivalent: "")
        hello.isEnabled = false
        return [hello]
    }

    static func build(kit: CraftKit) -> NSMenu {
        let menu = NSMenu()
        for item in items() { menu.addItem(item) }
        menu.addItem(.separator())
        for item in kit.menuItems() { menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit {{NAME}}", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }
}

MainActor.assumeIsolated {
    if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
