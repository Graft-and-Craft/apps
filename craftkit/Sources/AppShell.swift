import AppKit
import ServiceManagement
import SwiftUI

/// AppShell: the parts of a small Mac app that aren't its idea. The menus, a window, a menu-bar panel,
/// the made-up-data screenshot (`./gc screenshot`) and the self-test's report.
///
/// No SwiftUI macros (`@State`, `@Observable`): the Command Line Tools don't ship their plugins, and
/// every app here must build without Xcode. Views read an `ObservableObject` instead.
@MainActor
enum AppShell {
    // MARK: Arguments

    /// `--demo-shot <file>`: show made-up data, draw the window into this PNG, quit.
    static var shotPath: String? { value(after: "--demo-shot") }
    /// Made-up data only: nothing on this Mac is read or changed.
    static var isDemo: Bool { shotPath != nil || CommandLine.arguments.contains("--demo") }

    static func value(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    // MARK: Running

    /// Starts the app. `dock`: a window app with a Dock icon; otherwise it lives in the menu bar.
    static func run(_ delegate: NSApplicationDelegate, dock: Bool, selfTest: () -> Int32) -> Never {
        if CommandLine.arguments.contains("--selftest") { exit(selfTest()) }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(dock ? .regular : .accessory)
        app.mainMenu = mainMenu()
        app.run()
        exit(0)
    }

    static var appName: String { Bundle.main.infoDictionary?["CFBundleName"] as? String ?? ProcessInfo.processInfo.processName }

    // MARK: Menus

    /// The standard menus. Without Edit, ⌘C and ⌘V do nothing in text fields; `file` goes between.
    static func mainMenu(file: [NSMenuItem] = [], kit: CraftKit? = nil) -> NSMenu {
        let kit = kit ?? .shared
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
        }
        func item(_ title: String, _ action: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        add(appName, [item("About \(appName)", "orderFrontStandardAboutPanel:"), .separator()]
            + kit.menuItems().dropFirst()   // About already says the version
            + [.separator(), item("Hide \(appName)", "hide:", "h"), item("Hide Others", "hideOtherApplications:", "h", [.command, .option]),
               .separator(), item("Quit \(appName)", "terminate:", "q")])
        add("File", file + (file.isEmpty ? [] : [.separator()]) + [item("Close Window", "performClose:", "w")])
        add("Edit", [item("Undo", "undo:", "z"), item("Redo", "redo:", "z", [.command, .shift]), .separator(),
                     item("Cut", "cut:", "x"), item("Copy", "copy:", "c"), item("Paste", "paste:", "v"), item("Select All", "selectAll:", "a")])
        add("Window", [item("Minimize", "performMiniaturize:", "m"), item("Zoom", "performZoom:")])
        return main
    }

    // MARK: Windows

    static func window<V: View>(_ title: String, size: CGSize, minSize: CGSize, _ view: V) -> NSWindow {
        let w = (isDemo ? DemoWindow.self : NSWindow.self).init(contentRect: CGRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentMinSize = minSize
        let host = FirstClickHostingView(rootView: asActive(view))
        host.sizingOptions = []   // the window has the size it's given; SwiftUI would grow it to fit
        w.contentView = host
        w.setContentSize(size)
        w.center()
        if !isDemo { w.setFrameAutosaveName("main") }
        return w
    }

    /// In a screenshot, switches and buttons have their active colors.
    static func asActive<V: View>(_ view: V) -> AnyView { isDemo ? AnyView(view.environment(\.controlActiveState, .key)) : AnyView(view) }

    /// The demo's window: drawn as the active one, also when another app is in front or the screen is locked.
    private final class DemoWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
        @objc func _hasMainAppearance() -> Bool { true }
        @objc func _hasActiveControls() -> Bool { true }
    }


    /// Controls work on the first click, also when another app is in front.
    final class FirstClickHostingView<V: View>: NSHostingView<V> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    // MARK: Screenshot

    /// Draws `window` on a soft backdrop into the `--demo-shot` file, then quits.
    static func takeShot(of window: NSWindow, tint: (NSColor, NSColor), after delay: TimeInterval = 1.0) {
        guard let path = shotPath else { return }
        NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
        // Three by two for every app, so their pictures line up on the site.
        func around(_ f: CGRect) -> CGRect {
            let height = max(f.height + 112, (f.width + 112) / 1.5).rounded()
            return f.insetBy(dx: (f.width - (height * 1.5).rounded()) / 2, dy: (f.height - height) / 2)
        }
        let back = NSWindow(contentRect: around(window.frame), styleMask: [.borderless], backing: .buffered, defer: false)
        back.isReleasedWhenClosed = false
        back.contentView = Backdrop(colors: [tint.0, tint.1])
        back.orderFront(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            back.setFrame(around(window.frame), display: true)
            exit(capture([window, back], to: path) ? 0 : 1)
        }
    }

    private final class Backdrop: NSView {
        let colors: [NSColor]
        init(colors: [NSColor]) { self.colors = colors; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func draw(_ dirtyRect: NSRect) { NSGradient(colors: colors)!.draw(in: bounds, angle: -60) }
    }

    /// Captures this app's own windows (front first), which macOS allows without Screen Recording
    /// permission. Looked up at run time because newer SDKs hide the call.
    static func capture(_ windows: [NSWindow], to path: String) -> Bool {
        typealias CreateImage = @convention(c) (CFArray, CGRect, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return false }
        var ids: [UnsafeRawPointer?] = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let array = CFArrayCreate(nil, &ids, ids.count, nil),
              let image = unsafeBitCast(symbol, to: CreateImage.self)(array, .null, 1 | 8)?.takeRetainedValue(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}

/// The Mac's own switch. AppKit draws it gray in a window that isn't in front, so a screenshot draws one in color.
struct MacSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        if AppShell.isDemo {
            Capsule().fill(configuration.isOn ? Color.blue : Color.primary.opacity(0.18)).frame(width: 38, height: 18)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) { Capsule().fill(.white).frame(width: 23, height: 14).padding(2) }
        } else {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A menu-bar app: an icon that opens a panel, and the panel's ⋯ menu.
@MainActor
final class MenuBarPanel: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    var onOpen: () -> Void = {}
    var onClose: () -> Void = {}
    /// The app's own lines at the top of the ⋯ menu.
    var extraItems: () -> [NSMenuItem] = { [] }

    init<V: View>(symbol: String, _ view: V) {
        super.init()
        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        setSymbol(symbol)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func setSymbol(_ symbol: String, title: String = "") {
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppShell.appName)
        item.button?.title = title
        item.button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp { return showMenu() }
        popover.isShown ? popover.performClose(nil) : open()
    }

    /// When the person opens the app. At login it starts quietly.
    func openAtLaunch() {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == AEEventID(kAEOpenApplication) && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !atLogin { open() }
    }

    func open() { open(tries: 60) }

    private func open(tries: Int) {
        guard let button = item.button, !popover.isShown else { return }
        // A new icon has no height for a moment, and until then macOS shows no panel and says nothing.
        if (button.window?.frame.height ?? 0) < 1 {
            if tries > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.open(tries: tries - 1) } }
            return
        }
        onOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Nothing to see, nothing to keep up to date.
        guard popover.isShown else { return onClose() }
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }

    var isOpen: Bool { popover.isShown }
    func close() { popover.close() }
    func remove() { NSStatusBar.system.removeStatusItem(item) }

    func popoverDidClose(_ notification: Notification) { onClose() }

    /// Opening the app again (from Spotlight or Finder) shows the panel: the icon may be behind the notch.
    func reopened() { if !popover.isShown { open() } }

    func menu() -> NSMenu {
        let menu = NSMenu()
        let own = extraItems()
        own.forEach(menu.addItem)
        if !own.isEmpty { menu.addItem(.separator()) }
        if Bundle.main.bundleIdentifier != nil {
            let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            menu.addItem(login)
            menu.addItem(.separator())
        }
        CraftKit.shared.menuItems().forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit \(AppShell.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    @objc func showMenu() { menu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }

    @objc private func toggleLogin() {
        let login = SMAppService.mainApp
        do { if login.status == .enabled { try login.unregister() } else { try login.register() } }
        catch { SMAppService.openSystemSettingsLoginItems() }
    }
}

extension AppShell {
    /// The panel in a window of its own, for the screenshot: rounded, with no title bar.
    static func panelWindow<V: View>(_ view: V) -> NSWindow {
        let host = NSHostingView(rootView: asActive(view).background(Color(nsColor: .windowBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: 14)))
        let w = (isDemo ? DemoWindow.self : NSWindow.self).init(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.contentView = host
        w.center()
        return w
    }

    /// Asks before something that can't be taken back.
    static func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// The top of a menu-bar panel: its title, an optional line under it, and the ⋯ menu.
struct PanelHeader: View {
    let title: String
    var detail: String? = nil
    let menu: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            Button(action: menu) { Image(systemName: "ellipsis.circle").font(.system(size: 15)).frame(width: 26, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.borderless).help("Updates, Open at Login, Quit").accessibilityLabel("More")
        }
    }
}

/// The self-test's report: one line per check, and the exit code.
@MainActor
final class Checks {
    private var failures = 0
    private var count = 0

    func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        count += 1
        let why = ok ? "" : detail()
        print("\(ok ? "PASS" : "FAIL")  \(name)\(why.isEmpty ? "" : ": \(why)")")
        if !ok { failures += 1 }
    }

    func equal<T: Equatable>(_ name: String, _ got: T, _ want: T) { check(name, got == want, "got \(got), want \(want)") }

    /// Runs the main loop until `done`, so asynchronous work can finish.
    @discardableResult
    func wait(_ seconds: TimeInterval = 5, for done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return done()
    }

    /// A new empty folder, removed by `body`'s end.
    func inTempFolder(_ body: @MainActor (URL) throws -> Void) {
        // The real path (/private/var…), so paths compare equal to what the file system reports.
        let dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("gc-selftest-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            try body(dir)
        } catch { check("no error", false, "\(error)") }
    }

    /// A menu-bar panel opens when asked right at launch, tells the app once, and tells it when it closes.
    func panel() {
        var opened = 0, closed = 0
        let panel = MenuBarPanel(symbol: "circle", Text("Test").padding(30))
        panel.onOpen = { opened += 1 }
        panel.onClose = { closed += 1 }
        panel.open()
        wait { panel.isOpen }
        check("the panel opens at launch", panel.isOpen && opened == 1, "open \(panel.isOpen), told \(opened) times")
        panel.close()
        wait { !panel.isOpen && closed > 0 }
        check("and closes", !panel.isOpen && closed == 1, "open \(panel.isOpen), told \(closed) times")
        panel.remove()
    }

    /// Checks every app shares: the menus, and no updater in a build without a feed.
    func shell(bundleID: String) {
        let kit = CraftKit(info: ["CFBundleName": "X", "CFBundleShortVersionString": "1.0.0", "GCAppPageURL": "http://localhost:3100/apps/x"])
        check("the menu links to Suggest a Feature", kit.menuItems().map(\.title).contains("Suggest a Feature…"))
        let edit = AppShell.mainMenu(kit: kit).items.first { $0.title == "Edit" }?.submenu?.items.map(\.title) ?? []
        check("the Edit menu has Copy and Paste", edit.contains("Copy") && edit.contains("Paste"))
        let plain = CraftKit(info: ["CFBundleName": "X"])
        plain.start()
        check("no feed, no updater", !plain.isAvailable)
        if let id = Bundle.main.bundleIdentifier { equal("the bundle ID comes from app.json", id, bundleID) }
    }

    // MARK: Using the window as a person would

    /// Shows `view` in a real window, placed off every screen so it covers nobody's work.
    func open<V: View>(_ view: V, size: CGSize) -> NSWindow {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        // SwiftUI builds what VoiceOver reads only once something asks for it.
        let ask = NSSelectorFromString("accessibilitySetValue:forAttribute:")   // by name: there's no newer way, and the old one warns
        if NSApp.responds(to: ask) { _ = NSApp.perform(ask, with: true, with: "AXEnhancedUserInterface") }
        let w = AppShell.window("Self-test", size: size, minSize: size, view)
        w.setFrameAutosaveName("")
        w.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        w.orderFront(nil)
        settle()
        return w
    }

    func settle(_ seconds: TimeInterval = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Presses the control with this accessibility label (what VoiceOver reads), as VoiceOver would.
    /// Fails when it isn't in the window or is switched off.
    func press(_ label: String, in window: NSWindow) {
        settle()
        guard let found = Self.find(window, { Self.label($0) == label && Self.canPress($0) }) else {
            return check("can press “\(label)”", false, "in the window: \(labels(in: window).joined(separator: " | "))")
        }
        // A segment of a picker does what's asked but answers no.
        let pressed = (found as AnyObject).accessibilityPerformPress?() == true
        check("can press “\(label)”", pressed || Self.ask(found, "accessibilityRole") as? String == "AXRadioButton")
        settle()
    }

    /// Everything VoiceOver can read in the window.
    func labels(in window: NSWindow) -> [String] {
        settle(0.05)
        var all: [String] = []
        _ = Self.find(window) { let l = Self.label($0); if !l.isEmpty, all.last != l { all.append(l) }; return false }
        return all
    }

    // SwiftUI's elements answer the accessibility calls without declaring the protocol, so ask by name.
    private static func ask(_ e: Any, _ key: String) -> Any? {
        guard let o = e as? NSObject else { return nil }
        let getter = key == "accessibilityEnabled" ? "isAccessibilityEnabled" : key
        return o.responds(to: Selector((getter))) ? o.value(forKey: key) : nil
    }

    private static func label(_ e: Any) -> String {
        for key in ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"] {
            if let text = ask(e, key) as? String, !text.isEmpty { return text }
        }
        return ""
    }

    private static func canPress(_ e: Any) -> Bool {
        guard let role = ask(e, "accessibilityRole") as? String else { return false }
        return ["AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXDisclosureTriangle", "AXLink"].contains(role)
            && ask(e, "accessibilityEnabled") as? Bool != false
    }

    private static func find(_ element: Any, depth: Int = 0, _ match: (Any) -> Bool) -> Any? {
        if match(element) { return element }
        guard depth < 60, let children = ask(element, "accessibilityChildren") as? [Any] else { return nil }
        for child in children { if let hit = find(child, depth: depth + 1, match) { return hit } }
        return nil
    }

    func finish() -> Int32 {
        print(failures == 0 ? "ALL PASSED (\(count))" : "\(failures) of \(count) FAILED")
        return failures == 0 ? 0 : 1
    }
}

// MARK: - Small views every app uses

/// A drop target that fills its space: an icon, what to drop, and a button that does the same.
struct DropPrompt: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44, weight: .light)).foregroundStyle(.secondary).padding(.bottom, 4)
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button(button, action: action).controlSize(.large).padding(.top, 8)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Accepts files dropped from Finder.
    func onFiles(_ take: @escaping @MainActor ([URL]) -> Void) -> some View {
        onDrop(of: [.fileURL], isTargeted: nil) { providers in
            let group = DispatchGroup()
            let lock = NSLock()
            var found: [Int: URL] = [:]
            for (i, p) in providers.enumerated() {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { lock.lock(); found[i] = url; lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                let urls = found.sorted { $0.key < $1.key }.map(\.value)
                MainActor.assumeIsolated { if !urls.isEmpty { take(urls) } }
            }
            return true
        }
    }
}

/// "1.2 GB", as Finder counts.
func byteText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
