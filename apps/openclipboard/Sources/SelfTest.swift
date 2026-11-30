import AppKit

/// `OpenClipboard --selftest` checks capture, paste-back, pinning, the history
/// cap and the history upgrade without touching the user's clipboard or library:
/// it uses a private named pasteboard, a temp folder and a separate defaults suite.
///
/// Expected values are written out by hand from what each behaviour should do,
/// not computed from the code under test.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL")  \(name)")
            if !ok { failures += 1 }
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("openclipboard-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let pb = NSPasteboard(name: NSPasteboard.Name("app.graftandcraft.openclipboard.selftest.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let suite = "app.graftandcraft.openclipboard.selftest"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        var front: (name: String?, bundleID: String?) = ("TextEdit", "com.apple.TextEdit")
        func makeStore(_ dir: URL) -> ClipboardStore {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return ClipboardStore(pasteboard: pb, directory: dir, defaults: defaults, frontmostApp: { front })
        }
        func copyText(_ s: String, rtf: Data? = nil, into store: ClipboardStore) {
            pb.clearContents()
            if let rtf { pb.setData(rtf, forType: .rtf) }
            pb.setString(s, forType: .string)
            store.capture()
        }

        // Capture and classification
        let store = makeStore(root.appendingPathComponent("main"))
        copyText("hello world", into: store)
        check("plain text is kind text", store.items.first?.kind == .text)
        check("source app recorded", store.items.first?.sourceBundleID == "com.apple.TextEdit")
        copyText("https://example.com/page?q=1", into: store)
        check("URL is kind link", store.items.first?.kind == .link)
        copyText("#3b82f6", into: store)
        check("hex colour is kind color", store.items.first?.kind == .color)
        copyText("func add(a: Int) -> Int {\n    return a + 1\n}", into: store)
        check("multi-line Swift is kind code", store.items.first?.kind == .code)
        copyText("Hi team,\nlet me know what you think.", into: store)
        check("multi-line prose stays text", store.items.first?.kind == .text)

        copyText("hello world", into: store)
        check("re-copy moves to front, no duplicate",
              store.items.first?.text == "hello world" && store.items.filter { $0.text == "hello world" }.count == 1)

        // Rich text and plain-text paste
        let rtf = NSAttributedString(string: "Bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
            .rtf(from: NSRange(location: 0, length: 4), documentAttributes: [:])!
        copyText("Bold", rtf: rtf, into: store)
        let rich = store.items.first!
        check("rich text stored with RTF", rich.rtf != nil)
        store.write(rich, plain: false)
        check("normal paste keeps RTF", pb.data(forType: .rtf) != nil && pb.string(forType: .string) == "Bold")
        store.write(rich, plain: true)
        check("plain paste drops RTF", pb.data(forType: .rtf) == nil && pb.string(forType: .string) == "Bold")
        let countBefore = store.items.count
        store.poll()
        check("our own write is not recorded again", store.items.count == countBefore)

        // Images
        let image = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { rect in
            NSColor.systemPink.setFill(); rect.fill(); return true
        }
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 40, height: 30))
        NSGraphicsContext.restoreGraphicsState()
        let png = rep.representation(using: .png, properties: [:])!
        pb.clearContents()
        pb.setData(png, forType: .png)
        store.capture()
        let img = store.items.first!
        let imgURL = store.imageURL(for: img)
        check("PNG is kind image, 40 × 30", img.kind == .image && img.pixelWidth == 40 && img.pixelHeight == 30)
        check("image file saved", imgURL.map { FileManager.default.fileExists(atPath: $0.path) } == true)

        // Files (with the file name as text and an icon, like Finder)
        let fileURL = root.appendingPathComponent("report.txt")
        try? "x".write(to: fileURL, atomically: true, encoding: .utf8)
        pb.clearContents()
        pb.writeObjects([fileURL as NSURL])
        pb.setString("report.txt", forType: .string)
        pb.setData(png, forType: .tiff)
        store.capture()
        check("Finder-style copy is kind file, not text or image",
              store.items.first?.kind == .file && store.items.first?.filePaths == [fileURL.path])
        store.write(store.items.first!)
        let pasted = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        check("file pastes back as a file URL", pasted?.first?.path == fileURL.path)

        // Pinboards survive the history cap; images stay while a pinned copy uses them
        let board = store.addPinboard(named: "Snippets")
        store.pin(img, to: board)
        let pinnedText = store.items.first { $0.text == "hello world" }!
        store.pin(pinnedText, to: board)
        for n in 1...120 { copyText("filler \(n)", into: store) }
        check("history capped at 100", store.items(in: nil).count == 100)
        check("both pinned items kept", store.items(in: board.id).count == 2)
        check("pinned image file kept after its history copy aged out",
              imgURL.map { FileManager.default.fileExists(atPath: $0.path) } == true)
        store.delete(board)
        check("deleting the board deletes the now-unused image",
              imgURL.map { FileManager.default.fileExists(atPath: $0.path) } == false)

        // Excluded apps and concealed copies
        front = ("1Password", "com.1password.1password")
        copyText("secret-from-1password", into: store)
        check("copy from an excluded app is skipped", !store.items.contains { $0.text == "secret-from-1password" })
        front = ("TextEdit", "com.apple.TextEdit")
        pb.clearContents()
        pb.setString("concealed", forType: .string)
        pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        store.capture()
        check("copy marked concealed is skipped", !store.items.contains { $0.text == "concealed" })

        // Upgrade from a version-1 history.json
        let v1Dir = root.appendingPathComponent("v1")
        try? FileManager.default.createDirectory(at: v1Dir, withIntermediateDirectories: true)
        let v1 = """
        [{"id":"11111111-1111-1111-1111-111111111111","text":"https://old.example.com","copiedAt":700000000,"sourceApp":"Safari"},
         {"id":"22222222-2222-2222-2222-222222222222","text":"old note","copiedAt":699999000}]
        """
        try? v1.write(to: v1Dir.appendingPathComponent("history.json"), atomically: true, encoding: .utf8)
        let upgraded = makeStore(v1Dir)
        check("v1 history: both items loaded", upgraded.items.count == 2)
        check("v1 history: kinds worked out (link, text)",
              upgraded.items.map(\.kind) == [.link, .text])
        check("v1 history: backup kept",
              FileManager.default.fileExists(atPath: v1Dir.appendingPathComponent("history.v1-backup.json").path))
        let reloaded = makeStore(v1Dir)
        check("v1 history: reloads from library.json", reloaded.items.map(\.text) == ["https://old.example.com", "old note"])

        // An unreadable library is moved aside, not overwritten
        let badDir = root.appendingPathComponent("bad")
        try? FileManager.default.createDirectory(at: badDir, withIntermediateDirectories: true)
        try? "{not json".write(to: badDir.appendingPathComponent("library.json"), atomically: true, encoding: .utf8)
        _ = makeStore(badDir)
        let aside = (try? FileManager.default.contentsOfDirectory(atPath: badDir.path))?
            .filter { $0.hasPrefix("library.unreadable-") } ?? []
        check("unreadable library moved aside", aside.count == 1)

        // Preview sizing follows the content
        let limit = CGSize(width: 1600, height: 900)
        let maxContent = CGSize(width: limit.width - PreviewSizing.chrome.width, height: limit.height - PreviewSizing.chrome.height)
        let short = PreviewSizing.size(for: ClipItem(kind: .text, text: "hi"), imageURL: nil, limit: limit)
        check("one-word text gets the narrowest panel (420 + 40)", short.width == 460)
        check("one-word text gets a short panel (under 120 pt)", short.height < 120)
        let longLine = String(repeating: "word ", count: 400)
        let wrapped = PreviewSizing.size(for: ClipItem(kind: .text, text: longLine), imageURL: nil, limit: limit)
        check("a very long line wraps at 900 pt (+ 40)", wrapped.width == 940 && wrapped.height > short.height)
        let tall = PreviewSizing.size(
            for: ClipItem(kind: .text, text: Array(repeating: "line", count: 2000).joined(separator: "\n")),
            imageURL: nil, limit: limit)
        check("2000 lines stop at the height limit and scroll", tall.height == limit.height)
        check("800 × 600 px image shows at 400 × 300 pt on a Retina screen",
              PreviewSizing.imageSize(pixels: CGSize(width: 800, height: 600), max: maxContent, scale: 2)
                  == CGSize(width: 400, height: 300))
        let big = PreviewSizing.imageSize(pixels: CGSize(width: 8000, height: 4000), max: CGSize(width: 1000, height: 800), scale: 2)
        check("8000 × 4000 px image shrinks to fit, keeping its shape", big == CGSize(width: 1000, height: 500))

        // The shortcut that opens the strip
        let cmd = UInt32(1 << 8), shift = UInt32(1 << 9), option = UInt32(1 << 11), control = UInt32(1 << 12)
        check("default shortcut is ⌃⌘ on the Z key (key code 6)",
              Shortcut.default.keyCode == 6 && Shortcut.default.carbonModifiers == cmd | control)
        check("label puts modifiers in menu order: ⌃⌥⇧⌘F5",
              Shortcut(keyCode: 96, carbonModifiers: cmd | shift | option | control).label == "⌃⌥⇧⌘F5")
        check("label names special keys: ⌥⌘Space",
              Shortcut(keyCode: 49, carbonModifiers: cmd | option).label == "⌥⌘Space")
        check("⌃ + key is allowed", Shortcut(keyCode: 6, carbonModifiers: control).isAllowed)
        check("⌥ + key is allowed", Shortcut(keyCode: 6, carbonModifiers: option).isAllowed)
        check("⌘ + key alone is refused (would take ⌘C, ⌘Q… from every app)",
              !Shortcut(keyCode: 8, carbonModifiers: cmd).isAllowed)
        check("⇧ + key alone is refused", !Shortcut(keyCode: 6, carbonModifiers: shift).isAllowed)
        check("a bare key is refused", !Shortcut(keyCode: 6, carbonModifiers: 0).isAllowed)
        defaults.removePersistentDomain(forName: suite)
        check("no saved shortcut loads the default", Shortcut.load(from: defaults) == .default)
        let custom = Shortcut(keyCode: 9, carbonModifiers: option | cmd)
        custom.save(to: defaults)
        check("a saved shortcut loads back", Shortcut.load(from: defaults) == custom)
        defaults.set(["keyCode": 8, "modifiers": Int(cmd)], forKey: Shortcut.defaultsKey)
        check("a saved ⌘-only shortcut is ignored in favour of the default", Shortcut.load(from: defaults) == .default)
        defaults.removePersistentDomain(forName: suite)

        // Text size
        defaults.removePersistentDomain(forName: suite)
        let textSize = TextScale(defaults: defaults)
        check("text size starts at 100%", textSize.value == 1 && textSize.percentLabel == "100%")
        textSize.bigger(); textSize.bigger(); textSize.bigger()
        check("three steps up is exactly 130%, no rounding drift", textSize.value == 1.3 && textSize.percentLabel == "130%")
        check("text size is saved and loads back", TextScale(defaults: defaults).value == 1.3)
        for _ in 0..<20 { textSize.bigger() }
        check("text size stops at 160%", textSize.value == 1.6 && !textSize.canGrow && textSize.canShrink)
        for _ in 0..<20 { textSize.smaller() }
        check("text size stops at 80%", textSize.value == 0.8 && !textSize.canShrink && textSize.canGrow)
        textSize.reset()
        check("⌘0 reset goes back to 100%", textSize.value == 1)
        defaults.set(5.0, forKey: TextScale.defaultsKey)
        check("an out-of-range saved size is clamped to 160%", TextScale(defaults: defaults).value == 1.6)
        defaults.removePersistentDomain(forName: suite)
        check("cards grow with the text: 150% is 390 × 384",
              ClipCard.size(scale: 1.5) == CGSize(width: 390, height: 384))
        let paragraph = String(repeating: "some words here ", count: 80)
        let previewAt100 = PreviewSizing.size(for: ClipItem(kind: .text, text: paragraph), imageURL: nil, limit: limit)
        let previewAt150 = PreviewSizing.size(
            for: ClipItem(kind: .text, text: paragraph), imageURL: nil, limit: limit, scale: 1.5)
        check("the preview is measured at the text size (taller at 150%)", previewAt150.height > previewAt100.height)

        // CraftKit (shared updater + Graft & Craft menu items): a build without a feed never offers updates
        let kit = CraftKit(info: ["CFBundleName": "OpenClipboard", "CFBundleShortVersionString": "1.2.3"])
        kit.start()
        check("updates stay off without a feed and key", !kit.isAvailable)
        let titles = kit.menuItems().map(\.title)
        check("no update items without a feed", !titles.contains("Check for Updates…"))
        check("the version item names the app", titles.first == "OpenClipboard 1.2.3")
        let page = CraftKit(info: ["CFBundleName": "OpenClipboard", "CFBundleShortVersionString": "1.2.3",
                                   "GCAppPageURL": "http://localhost:3100/apps/openclipboard"])
        check("an app page adds What's New and Suggest a Feature",
              page.menuItems().map(\.title).suffix(2) == ["What's New & Release Notes", "Suggest a Feature…"])
        check("Suggest a Feature opens the app page's suggest form",
              page.suggestURL?.absoluteString == "http://localhost:3100/apps/openclipboard/suggest")

        // --demo (screenshots): a made-up history in a temp folder, never the real library
        let demo = Demo.makeStore()
        check("the demo history lives in a temp folder, not Application Support",
              demo.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path)
                  && demo.directory != ClipboardStore.defaultDirectory())
        check("the demo history shows every kind of card",
              Set(demo.items(in: nil).map(\.kind)) == Set(ClipKind.allCases))
        check("the demo has a pinboard with something pinned",
              demo.pinboards.count == 1 && !demo.items(in: demo.pinboards[0].id).isEmpty)
        check("the demo image and file exist on disk",
              demo.items.compactMap { demo.imageURL(for: $0) }.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
                  && demo.items.flatMap { $0.filePaths ?? [] }.allSatisfy { FileManager.default.fileExists(atPath: $0) })
        try? FileManager.default.removeItem(at: demo.directory)

        defaults.removePersistentDomain(forName: suite)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}
