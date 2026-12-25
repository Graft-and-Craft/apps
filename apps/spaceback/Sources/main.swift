import AppKit
import SwiftUI

/// SpaceBack: what fills the disk, and what can go.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let model = SpaceModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let choose = NSMenuItem(title: "Choose Folder…", action: #selector(chooseFolder), keyEquivalent: "o"), again = NSMenuItem(title: "Measure Again", action: #selector(scan), keyEquivalent: "r")
        [choose, again].forEach { $0.target = self }
        NSApp.mainMenu = AppShell.mainMenu(file: [choose, again])
        window = AppShell.window("SpaceBack", size: CGSize(width: 600, height: AppShell.isDemo ? 640 : 680), minSize: CGSize(width: 480, height: 420), SpaceView(model: model) { [weak self] in self?.chooseFolder() })
        window.makeKeyAndOrderFront(nil)
        if AppShell.isDemo { Demo.fill(model); return AppShell.takeShot(of: window, tint: Demo.tint) }
        CraftKit.shared.start()
        NSApp.activate(ignoringOtherApps: true)
        model.scan()
    }

    @objc private func scan() { if model.page == .folders, let f = model.folder { model.look(f) } else { model.scan() } }
    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Measure"
        if panel.runModal() == .OK, let url = panel.url { model.page = .folders; model.look(url) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// A made-up full Mac for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.76, green: 0.92, blue: 0.90, alpha: 1), NSColor(srgbRed: 0.22, green: 0.52, blue: 0.62, alpha: 1))

    static func fill(_ model: SpaceModel) {
        func item(_ name: String, _ gb: Double, _ inUse: Bool = false) -> Leftover { Leftover(url: URL(fileURLWithPath: "/demo/\(name)"), name: name, bytes: Int64(gb * 1e9), isInUse: inUse) }
        let kinds = [Kind(id: "xcode", title: "Xcode leftovers", after: "Xcode makes these again the next time you build or connect a device.", items: [item("Builds and indexes", 21.4), item("Files for connected iOS devices", 9.8)]),
                     Kind(id: "caches", title: "App caches", after: "Apps fill these again as they need them. The first start after may be slower.", items: [item("Spotify", 6.2), item("Google Chrome", 3.1, true), item("Homebrew", 1.9), item("Slack", 0.8)]),
                     Kind(id: "tools", title: "Command-line downloads", after: "npm, pip, Cargo and others download again what a project needs.", items: [item("npm", 5.6)]),
                     Kind(id: "installers", title: "Installers in Downloads", after: "Disk images and packages you got more than 30 days ago. The apps you installed stay.", items: [item("Printer Driver.pkg", 1.4)])]
        model.show(kinds, disk: Space.Disk(size: 494_000_000_000, free: 21_300_000_000, clearable: 9_000_000_000),
                   chosen: Set(kinds[0].items.map(\.id) + ["/demo/Spotify", "/demo/Homebrew", "/demo/Slack"]), open: ["caches"])
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
