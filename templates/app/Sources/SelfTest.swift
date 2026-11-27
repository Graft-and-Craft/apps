import AppKit

/// `{{EXECUTABLE}} --selftest`: checks that run without a screen or the user's data.
/// `./gc test --tier full` builds the app and runs this; add a check for each thing the app does.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL")  \(name)")
            if !ok { failures += 1 }
        }

        // The menu: the app's items, then the Graft & Craft section, then Quit.
        let kit = CraftKit(info: ["CFBundleName": "{{NAME}}", "CFBundleShortVersionString": "1.0.0",
                                  "GCAppPageURL": "http://localhost:3000/apps/{{SLUG}}"])
        let titles = AppMenu.build(kit: kit).items.map(\.title)
        check("the menu ends with Quit", titles.last == "Quit {{NAME}}")
        check("the menu shows the version", titles.contains("{{NAME}} 1.0.0"))
        check("the menu links to Suggest a Feature", titles.contains("Suggest a Feature…"))

        // Updates stay off in a build without a feed (a plain source build).
        let plain = CraftKit(info: ["CFBundleName": "{{NAME}}"])
        plain.start()
        check("no feed, no updater", !plain.isAvailable)

        // The real bundle, when run from a built .app.
        if Bundle.main.bundleIdentifier != nil {
            check("the bundle ID comes from app.json", Bundle.main.bundleIdentifier == "{{BUNDLE_ID}}")
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}
