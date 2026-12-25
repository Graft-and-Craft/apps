import AppKit
import SwiftUI

/// PagePile: pictures and PDFs in, one PDF (or one picture) out.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let pile = Pile()
    private lazy var actions = PileActions(pile: pile)
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !AppShell.isDemo { CraftKit.shared.start() }
        func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = actions
            return i
        }
        NSApp.mainMenu = AppShell.mainMenu(file: [item("Add…", #selector(PileActions.choose), "o"), item("Save PDF…", #selector(PileActions.savePDF), "s")])
        let w = AppShell.window("PagePile", size: CGSize(width: 860, height: AppShell.isDemo ? 420 : 560), minSize: CGSize(width: 720, height: 400), PileView(pile: pile, actions: actions))
        window = w
        if AppShell.isDemo { Demo.fill(pile) }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        AppShell.takeShot(of: w, tint: Demo.tint)
    }

    /// Files dropped on the icon, or opened with PagePile.
    func application(_ application: NSApplication, open urls: [URL]) { pile.add(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
