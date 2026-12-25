import AppKit
import Combine
import SwiftUI

/// NextPic: a picture viewer where the arrow keys go to the next file in the folder.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let roll = Roll(order: AppShell.isDemo ? .name : nil)
    private var watching: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = AppShell.mainMenu(file: [item("Open…", #selector(choose), "o"), item("Show in Finder", #selector(show), "R"), item("Copy Picture", #selector(copyPicture), "C"), .separator(),
                                                 item("Move to Trash", #selector(trash), "\u{8}"), item("Put Back", #selector(putBack), "z"), .separator(), item("Open Pictures from Finder with NextPic…", #selector(makeDefault), "")])
        NSApp.mainMenu?.insertItem(pictureMenu(), at: 3)
        makeWindow()
        if AppShell.isDemo { roll.open([Demo.folder().appendingPathComponent("Picture 4.png")]); return AppShell.takeShot(of: window, tint: Demo.tint, after: 1.5) }
        CraftKit.shared.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if key.lowercased() == key { i.keyEquivalentModifierMask = modifiers }
        i.target = self
        return i
    }

    /// The keys work as menu shortcuts, so they're also written down in the menu.
    private func pictureMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Picture")
        for i in [item("Next", #selector(next), "\u{F703}", []), item("Previous", #selector(previous), "\u{F702}", []), item("Next (Space)", #selector(next), " ", []), item("First", #selector(first), "\u{F729}", []), item("Last", #selector(last), "\u{F72B}", []), .separator(),
                  item("Zoom In", #selector(zoomIn), "+"), item("Zoom Out", #selector(zoomOut), "-"), item("Fit", #selector(fit), "0"), item("Turn on Screen", #selector(turn), "r")] { menu.addItem(i) }
        let top = NSMenuItem()
        top.submenu = menu
        return top
    }

    private func makeWindow() {
        guard window == nil else { return }
        window = AppShell.window("NextPic", size: CGSize(width: AppShell.isDemo ? 860 : 1000, height: AppShell.isDemo ? 580 : 720), minSize: CGSize(width: 640, height: 360),
                                 PicView(roll: roll, choose: { [weak self] in self?.choose() }, makeDefault: { [weak self] in self?.makeDefault() }))
        window.collectionBehavior.insert(.fullScreenPrimary)
        watching = roll.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.window.title = self?.roll.current?.lastPathComponent ?? "NextPic" } }
        window.makeKeyAndOrderFront(nil)
    }

    /// Finder's double-click arrives here, also before the window exists.
    func application(_ application: NSApplication, open urls: [URL]) { makeWindow(); roll.open(urls); window.makeKeyAndOrderFront(nil) }

    @objc private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .folder]
        if panel.runModal() == .OK { roll.open(panel.urls) }
    }
    @objc private func next() { roll.step(1) }
    @objc private func previous() { roll.step(-1) }
    @objc private func first() { roll.go(to: 0) }
    @objc private func last() { roll.go(to: roll.pictures.count - 1) }
    @objc private func zoomIn() { roll.zoom(by: 1.5) }
    @objc private func zoomOut() { roll.zoom(by: 1 / 1.5) }
    @objc private func fit() { roll.zoom = 1 }
    @objc private func turn() { roll.turns = (roll.turns + 1) % 4 }
    @objc private func trash() { roll.trash() }
    @objc private func putBack() { roll.putBack() }
    @objc private func show() { if let url = roll.current { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc private func copyPicture() { if let url = roll.current { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([url as NSURL]) } }

    @objc private func makeDefault() {
        guard AppShell.confirm("Open pictures with NextPic?", "Double-clicking a JPEG, PNG, HEIC, WebP, GIF, TIFF or BMP in Finder will open NextPic. To go back, select a picture, choose File, Get Info, then Open With, Preview, Change All.", button: "Use NextPic") else { return }
        Task { for kind in Roll.kinds { try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: kind) } }
    }

    func applicationDidBecomeActive(_ notification: Notification) { roll.refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Drawn landscapes for the screenshot.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.98, green: 0.78, blue: 0.66, alpha: 1), NSColor(srgbRed: 0.55, green: 0.42, blue: 0.68, alpha: 1))

    static func folder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nextpic-demo")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 1...12 { try? landscape(i).write(to: folder.appendingPathComponent("Picture \(i).png")) }
        return folder
    }

    static func landscape(_ n: Int) -> Data {
        let w = 1600, h = 1000
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let hue = CGFloat(n) / 12
        NSGradient(colors: [NSColor(hue: hue, saturation: 0.35, brightness: 0.98, alpha: 1), NSColor(hue: (hue + 0.28).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 0.72, alpha: 1)])!.draw(in: CGRect(x: 0, y: 0, width: w, height: h), angle: 90)
        NSColor(white: 1, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: CGRect(x: 1050, y: 600, width: 150, height: 150)).fill()
        for layer in 0..<4 {
            let path = NSBezierPath(), base = CGFloat(430 - layer * 110)
            path.move(to: CGPoint(x: 0, y: 0))
            for x in stride(from: 0, through: w, by: 20) { path.line(to: CGPoint(x: CGFloat(x), y: base + sin(CGFloat(x) / 260 + CGFloat(layer * 2 + n)) * 70 + sin(CGFloat(x) / 97 + CGFloat(layer)) * 24)) }
            path.line(to: CGPoint(x: w, y: 0)); path.close()
            NSColor(hue: (hue + 0.33).truncatingRemainder(dividingBy: 1), saturation: 0.45, brightness: 0.62 - CGFloat(layer) * 0.14, alpha: 1).setFill()
            path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}

MainActor.assumeIsolated { AppShell.run(AppDelegate(), dock: true, selfTest: SelfTest.run) }
