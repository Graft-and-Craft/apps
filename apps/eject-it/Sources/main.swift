import AppKit
import SwiftUI

/// Eject It: a menu-bar list of disks, with what's using each one.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let list = DiskList()
    private var panel: MenuBarPanel?
    private var shot: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo {
            Demo.fill(list)
            let w = AppShell.panelWindow(DiskView(list: list, menu: {}))
            shot = w
            w.orderFront(nil)
            return AppShell.takeShot(of: w, tint: Demo.tint)
        }
        CraftKit.shared.start()
        let panel = MenuBarPanel(symbol: "eject", DiskView(list: list, menu: { [weak self] in self?.panel?.showMenu() }))
        panel.onOpen = { [list] in list.start() }
        panel.onClose = { [list] in list.stop() }
        self.panel = panel
        panel.openAtLaunch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { panel?.reopened(); return false }
}

/// Made-up disks for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.72, green: 0.86, blue: 0.97, alpha: 1), NSColor(srgbRed: 0.42, green: 0.60, blue: 0.88, alpha: 1))

    static func fill(_ list: DiskList) {
        func disk(_ name: String, _ free: Int64, _ size: Int64) -> Disk { Disk(url: URL(fileURLWithPath: "/Volumes/\(name)"), name: name, free: free, size: size, isNetwork: false) }
        func user(_ app: String, _ path: String, _ program: String, _ pid: pid_t, _ places: [String]) -> DiskUser {
            DiskUser(owner: .init(name: app, bundle: path, pid: pid), pid: pid, program: program, places: places)
        }
        list.rows = [
            .init(disk: disk("Backup Drive", 612_000_000_000, 2_000_000_000_000),
                  users: [user("Preview", "/System/Applications/Preview.app", "Preview", 900_001, ["Trip/IMG_2041.jpg"]),
                          user("Terminal", "/System/Applications/Utilities/Terminal.app", "zsh", 900_002, ["Projects/website"])],
                  problem: "Quit what's using it, then eject again."),
            .init(disk: disk("Camera Card", 18_400_000_000, 64_000_000_000)),
        ]
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: false, selfTest: SelfTest.run) }
