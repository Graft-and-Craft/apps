import AppKit
import SwiftUI

/// KeepMic: a menu-bar app that puts the microphone back when headphones take it over.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var keeper: Keeper!
    private var panel: MenuBarPanel?
    private var shot: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo {
            keeper = Demo.keeper()
            let w = AppShell.panelWindow(KeepView(keeper: keeper, menu: {}))
            shot = w
            w.orderFront(nil)
            return AppShell.takeShot(of: w, tint: Demo.tint)
        }
        CraftKit.shared.start()
        keeper = Keeper()
        Audio.watch { [weak self] in self?.keeper.check() }
        let panel = MenuBarPanel(symbol: "mic", KeepView(keeper: keeper, menu: { [weak self] in self?.panel?.showMenu() }))
        panel.onOpen = { [weak self] in self?.keeper.check() }
        self.panel = panel
        panel.openAtLaunch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { panel?.reopened(); return false }
}

/// Made-up microphones for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.86, green: 0.82, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.52, green: 0.44, blue: 0.85, alpha: 1))

    static func keeper() -> Keeper {
        let store = UserDefaults(suiteName: "app.graftandcraft.keepmic.demo")!
        store.removePersistentDomain(forName: "app.graftandcraft.keepmic.demo")
        let desk = Mic(uid: "desk", name: "Desk Microphone", isBluetooth: false, isBuiltIn: false)
        let mac = Mic(uid: "mac", name: "MacBook Pro Microphone", isBluetooth: false, isBuiltIn: true)
        let pods = Mic(uid: "pods", name: "Sam's AirPods Pro", isBluetooth: true, isBuiltIn: false)
        var mics = [desk, mac], inUse = "desk"
        let keeper = Keeper(store: store, read: { (mics, inUse) }, use: { inUse = $0 })
        mics = [mac, pods]
        inUse = "pods"
        keeper.check()
        return keeper
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: false, selfTest: SelfTest.run) }
