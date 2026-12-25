import AppKit
import SwiftUI

/// WhatsBusy: a menu-bar list of what's using the processor, explained.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = BusyModel()
    private var panel: MenuBarPanel?
    private var shot: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo {
            Demo.fill(model)
            let w = AppShell.panelWindow(BusyView(model: model, menu: {}))
            shot = w
            w.orderFront(nil)
            return AppShell.takeShot(of: w, tint: Demo.tint)
        }
        CraftKit.shared.start()
        let panel = MenuBarPanel(symbol: "gauge.with.dots.needle.67percent", BusyView(model: model, menu: { [weak self] in self?.panel?.showMenu() }))
        panel.onOpen = { [model] in model.start() }
        panel.onClose = { [model] in model.stop() }
        self.panel = panel
        panel.openAtLaunch()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { panel?.reopened(); return false }
}

/// A made-up busy evening for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 1.0, green: 0.85, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.93, green: 0.49, blue: 0.36, alpha: 1))

    static func fill(_ model: BusyModel) {
        func item(_ name: String, _ percent: Double, _ megabytes: Int64, bundle: String? = nil, mine: Bool = true) -> BusyItem {
            BusyItem(id: name, name: name, bundle: bundle, percent: percent, memory: megabytes * 1_000_000, pids: [999_999], programs: [name], isMine: mine, isSystem: bundle == nil)
        }
        model.items = [item("photoanalysisd", 187, 640), item("Safari", 46, 1900, bundle: "/System/Cryptexes/App/System/Applications/Safari.app"), item("WindowServer", 31, 720, mine: false),
                       item("mds_stores", 22, 310, mine: false), item("Music", 6, 280, bundle: "/System/Applications/Music.app")]
        model.heat = "Your Mac is warm."
        model.open = "photoanalysisd"
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: false, selfTest: SelfTest.run) }
