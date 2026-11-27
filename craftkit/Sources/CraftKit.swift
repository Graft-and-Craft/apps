import AppKit
import Sparkle

/// CraftKit: what every Graft & Craft app shares. Compiled into each app by `./gc build`.
///
/// - Updates through Sparkle: a daily check, "Check for Updates…", and an "Install Updates
///   Automatically" toggle (off by default).
/// - The links back to the app's page on Graft & Craft, where its request thread, release notes
///   and thank-you board live.
///
/// Everything comes from Info.plist, which `./gc build` writes from the app's app.json:
/// `SUFeedURL`, `SUPublicEDKey` and `GCAppPageURL` exist only when the build was given a site.
/// A build without them (a plain source build) leaves the updater off and hides its menu items,
/// so building from source never asks anyone about updates.
///
/// In an app:
///     CraftKit.shared.start()                                   // in applicationDidFinishLaunching
///     for item in CraftKit.shared.menuItems() { menu.addItem(item) }   // in the menu-bar menu
@MainActor
final class CraftKit: NSObject {
    static let shared = CraftKit(info: Bundle.main.infoDictionary ?? [:])

    private let info: [String: Any]
    private var controller: SPUStandardUpdaterController?

    init(info: [String: Any]) {
        self.info = info
    }

    /// Whether this build can update itself.
    var isAvailable: Bool { controller != nil }

    func start() {
        guard controller == nil,
              let feed = info["SUFeedURL"] as? String, !feed.isEmpty,
              let key = info["SUPublicEDKey"] as? String, !key.isEmpty else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    /// On: new versions download in the background and install when the app quits.
    /// Off: the app still checks daily and asks before installing.
    var installsAutomatically: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set {
            guard let updater = controller?.updater else { return }
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = newValue
        }
    }

    /// "OpenClipboard 1.0.0".
    var versionLabel: String {
        let name = info["CFBundleName"] as? String ?? "App"
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        return "\(name) \(short)"
    }

    /// The app's page on Graft & Craft.
    var appPage: URL? { (info["GCAppPageURL"] as? String).flatMap(URL.init(string:)) }

    /// Where "Suggest a Feature…" goes: the app page's suggest form.
    var suggestURL: URL? { appPage?.appendingPathComponent("suggest") }

    // MARK: Menu items

    /// The menu-bar menu's Graft & Craft section: version, updates, and the links to the app's page.
    func menuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let version = NSMenuItem(title: versionLabel, action: nil, keyEquivalent: "")
        version.isEnabled = false
        items.append(version)
        if isAvailable {
            items.append(item("Check for Updates…", #selector(checkForUpdates(_:))))
            let auto = item("Install Updates Automatically", #selector(toggleAutomaticInstall(_:)))
            auto.state = installsAutomatically ? .on : .off
            items.append(auto)
        }
        if appPage != nil {
            items.append(item("What's New & Release Notes", #selector(openAppPage(_:))))
            items.append(item("Suggest a Feature…", #selector(openSuggest(_:))))
        }
        return items
    }

    private func item(_ title: String, _ selector: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc func checkForUpdates(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(sender)
    }

    @objc private func toggleAutomaticInstall(_ sender: NSMenuItem) {
        installsAutomatically.toggle()
    }

    @objc private func openAppPage(_ sender: Any?) {
        if let url = appPage { NSWorkspace.shared.open(url) }
    }

    @objc private func openSuggest(_ sender: Any?) {
        if let url = suggestURL { NSWorkspace.shared.open(url) }
    }
}
