import AppKit
import SwiftUI

/// DiffDrop: two files or folders side by side, with the differences marked.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let model = CompareModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo { model.drop(Demo.folders()) }
        let open = NSMenuItem(title: "Open…", action: #selector(choose), keyEquivalent: "o"), again = NSMenuItem(title: "Compare Again", action: #selector(reload), keyEquivalent: "r"), clear = NSMenuItem(title: "Start Over", action: #selector(clear), keyEquivalent: "n")
        [open, again, clear].forEach { $0.target = self }
        NSApp.mainMenu = AppShell.mainMenu(file: [clear, open, again])
        window = AppShell.window("DiffDrop", size: CGSize(width: AppShell.isDemo ? 940 : 1040, height: AppShell.isDemo ? 560 : 680), minSize: CGSize(width: 760, height: 400), CompareView(model: model) { [weak self] in self?.pick(left: $0) })
        window.makeKeyAndOrderFront(nil)
        if AppShell.isDemo { return AppShell.takeShot(of: window, tint: Demo.tint, after: 1.5) }
        CraftKit.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func pick(left: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose a file or folder. Choose two to fill both sides."
        guard panel.runModal() == .OK else { return }
        if panel.urls.count > 1 { model.drop(panel.urls) } else if let url = panel.url { model.set(url, onLeft: left) }
    }

    @objc private func choose() { pick(left: model.left == nil || model.right != nil) }
    @objc private func reload() { model.reload() }
    @objc private func clear() { model.clear() }

    func application(_ application: NSApplication, open urls: [URL]) { model.drop(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Two made-up versions of a small project for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.98, green: 0.80, blue: 0.80, alpha: 1), NSColor(srgbRed: 0.45, green: 0.72, blue: 0.58, alpha: 1))

    static func folders() -> [URL] {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("diffdrop-demo"), old = base.appendingPathComponent("Menu, March"), new = base.appendingPathComponent("Menu, April")
        try? FileManager.default.removeItem(at: base)
        for d in [old, new] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        func put(_ d: URL, _ name: String, _ text: String) { try? text.write(to: d.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        put(old, "dinner.txt", "Dinner\n\nTomato soup, bread  7.50\nGrilled trout with lemon  18.00\nMushroom risotto  15.00\nRoast chicken for two  32.00\n\nAsk about today's dessert.\nKitchen closes at 9 pm.\n")
        put(new, "dinner.txt", "Dinner\n\nPea soup, bread  7.50\nGrilled trout with lemon  19.50\nMushroom risotto  15.00\nAsparagus tart  14.00\nRoast chicken for two  32.00\n\nAsk about today's dessert.\nKitchen closes at 10 pm.\n")
        put(old, "drinks.txt", "Water\nTea\n"); put(new, "drinks.txt", "Water\nTea\nElderflower\n")
        put(old, "winter-specials.txt", "Stew\n"); put(new, "spring-specials.txt", "Lamb\n")
        for d in [old, new] { put(d, "allergens.txt", "Nuts\n"); put(d, "opening-hours.txt", "Daily\n") }
        return [old, new]
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
