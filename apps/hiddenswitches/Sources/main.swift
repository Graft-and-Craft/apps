import AppKit
import SwiftUI

/// HiddenSwitches: Mac settings that otherwise need Terminal, as switches that can be undone.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var model: SwitchModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppShell.isDemo ? Demo.model() : SwitchModel()
        NSApp.mainMenu = AppShell.mainMenu()
        window = AppShell.window("HiddenSwitches", size: CGSize(width: 620, height: AppShell.isDemo ? 620 : 700), minSize: CGSize(width: 480, height: 400), SwitchView(model: model))
        window.makeKeyAndOrderFront(nil)
        if AppShell.isDemo { return AppShell.takeShot(of: window, tint: Demo.tint) }
        CraftKit.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Someone may have changed a setting in Terminal meanwhile.
    func applicationDidBecomeActive(_ notification: Notification) { model?.refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// A few switches on, saved in private settings, for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.80, green: 0.90, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.33, green: 0.55, blue: 0.68, alpha: 1))

    static func model() -> SwitchModel {
        let name = "app.graftandcraft.hiddenswitches.demo"
        let memory = UserDefaults(suiteName: name)!
        memory.removePersistentDomain(forName: name)
        for domain in ["NSGlobalDomain", "com.apple.dock"] { UserDefaults().removePersistentDomain(forName: "\(name).\(domain)") }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("hiddenswitches-demo")
        try? FileManager.default.removeItem(at: home)
        let model = SwitchModel(home: home, prefix: name + ".", memory: memory, restart: { _ in })
        for id in ["home-end", "press-hold", "dock-delay"] { model.set(Switch.all.first { $0.id == id }!, true) }
        return model
    }
}

if let out = MainActor.assumeIsolated({ AppShell.value(after: "--try-home-end") }) { SelfTest.tryHomeEnd(out) }
MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
