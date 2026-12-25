import AppKit
import SwiftUI

/// CleanZip: zips without the Mac's own extra files.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let model = CleanModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppShell.isDemo { Demo.fill(model) }
        let open = NSMenuItem(title: "Choose Files…", action: #selector(choose), keyEquivalent: "o"), clean = NSMenuItem(title: "Clean a Folder or Disk…", action: #selector(chooseFolder), keyEquivalent: "O")
        [open, clean].forEach { $0.target = self }
        NSApp.mainMenu = AppShell.mainMenu(file: [open, clean])
        window = AppShell.window("CleanZip", size: CGSize(width: 520, height: AppShell.isDemo ? 460 : 520), minSize: CGSize(width: 440, height: 400),
                                 CleanView(model: model, choose: { [weak self] in self?.choose() }, chooseFolder: { [weak self] in self?.chooseFolder() }))
        window.makeKeyAndOrderFront(nil)
        if AppShell.isDemo { return AppShell.takeShot(of: window, tint: Demo.tint) }
        CraftKit.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK { model.drop(panel.urls) }
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Look for Mac-Only Files"
        panel.message = "Choose a folder or a USB stick. You'll see what's there before anything is deleted."
        if panel.runModal() == .OK, let url = panel.url { model.look(in: url) }
    }

    func application(_ application: NSApplication, open urls: [URL]) { model.drop(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Made-up results for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.98, green: 0.90, blue: 0.72, alpha: 1), NSColor(srgbRed: 0.86, green: 0.64, blue: 0.30, alpha: 1))

    static func fill(_ model: CleanModel) {
        model.add("From Alex clean.zip", "A copy without 23 Mac-only files. The original is still there.", URL(fileURLWithPath: "/tmp/From Alex clean.zip"))
        model.add("Homework.zip", "12 files, 4.8 MB. Left out 3 Mac-only files.", URL(fileURLWithPath: "/tmp/Homework.zip"))
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
