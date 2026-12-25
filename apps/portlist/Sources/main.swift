import AppKit
import SwiftUI

/// PortList: a menu-bar list of the ports in use, with who's using each one.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = PortModel()
    private var panel: MenuBarPanel?
    private var shot: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo {
            Demo.fill(model)
            let w = AppShell.panelWindow(PortView(model: model, menu: {}))
            shot = w
            w.orderFront(nil)
            return AppShell.takeShot(of: w, tint: Demo.tint)
        }
        CraftKit.shared.start()
        let panel = MenuBarPanel(symbol: "point.3.connected.trianglepath.dotted", PortView(model: model, menu: { [weak self] in self?.panel?.showMenu() }))
        panel.onOpen = { [model] in model.start() }
        panel.onClose = { [model] in model.stop() }
        self.panel = panel
        panel.openAtLaunch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { panel?.reopened(); return false }
}

/// Made-up servers for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.75, green: 0.93, blue: 0.82, alpha: 1), NSColor(srgbRed: 0.27, green: 0.66, blue: 0.56, alpha: 1))

    static func fill(_ model: PortModel) {
        let home = NSHomeDirectory(), now = Date()
        func port(_ n: Int, _ name: String, _ folder: String, _ minutes: Double, everyone: Bool = false, dev: Bool = true) -> Port {
            Port(number: n, everyone: everyone, pid: pid_t(900_000 + n), name: name, command: name, folder: folder.isEmpty ? nil : home + "/" + folder,
                 started: now.addingTimeInterval(-minutes * 60), bundle: nil, isDev: dev)
        }
        model.ports = [port(3000, "Next.js", "Projects/recipe-site", 42, everyone: true), port(5173, "Vite", "Projects/portfolio", 8),
                       port(5432, "Postgres", "Library/Postgres", 380), port(8000, "Python file server", "Desktop/holiday-photos", 3),
                       port(5000, "ControlCenter", "", 600, everyone: true, dev: false), port(7000, "ControlCenter", "", 600, everyone: true, dev: false)]
        model.localAddress = "192.168.1.24"
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: false, selfTest: SelfTest.run) }
