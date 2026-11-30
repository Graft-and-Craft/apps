import AppKit

/// `OpenClipboard --demo` opens the strip over a made-up history, for screenshots of the app in use
/// (`./gc screenshot openclipboard`).
///
/// Like the self-test it never touches the user's clipboard, library or settings: the history is
/// written to a new temp folder, the store watches a private pasteboard and keeps its settings in a
/// separate defaults suite, and the app registers no hotkey, menu-bar item or update check.
@MainActor
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") || shotPath != nil }

    /// `--demo-shot <file>`: draw the strip into this PNG, then quit.
    static var shotPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--demo-shot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// A window of the demo's own, filling the strip's frame just below it, so the glass blurs a soft
    /// gradient instead of whatever is on the user's screen.
    static func backdrop(behind strip: NSWindow) -> NSWindow {
        let window = NSWindow(contentRect: strip.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: strip.level.rawValue - 1)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.contentView = GradientView(frame: CGRect(origin: .zero, size: strip.frame.size))
        window.orderFront(nil)
        return window
    }

    /// Captures `windows` (front first) into a PNG. These are this app's own windows, which macOS
    /// lets an app capture without Screen Recording permission. The call is looked up at run time
    /// because newer SDKs hide it in favour of ScreenCaptureKit, which always asks for permission.
    static func capture(_ windows: [NSWindow], to path: String) -> Bool {
        typealias CreateImage = @convention(c) (CFArray, CGRect, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImageFromArray") else { return false }
        let create = unsafeBitCast(symbol, to: CreateImage.self)
        var ids: [UnsafeRawPointer?] = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let array = CFArrayCreate(nil, &ids, ids.count, nil),
              // kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution
              let image = create(array, .null, 1 | 8)?.takeRetainedValue() else { return false }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    private final class GradientView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            NSGradient(colors: [NSColor(srgbRed: 0.78, green: 0.87, blue: 0.81, alpha: 1),
                                NSColor(srgbRed: 0.91, green: 0.86, blue: 0.78, alpha: 1)])!.draw(in: bounds, angle: 20)
        }
    }

    static func makeStore() -> ClipboardStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("openclipboard-demo-\(UUID().uuidString)", isDirectory: true)
        let images = dir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)

        let imageName = "demo-photo.png"
        let (png, width, height) = photo()
        try? png.write(to: images.appendingPathComponent(imageName))
        let file = dir.appendingPathComponent("Packing list.txt")
        try? "Passport\nCharger\nRain jacket\nBook for the train\nSnacks\n".write(to: file, atomically: true, encoding: .utf8)

        let board = Pinboard(id: UUID(), name: "Snippets", colorIndex: 2)
        let now = Date()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let items: [ClipItem] = [
            ClipItem(kind: .link, text: "https://developer.apple.com/documentation/appkit/nspasteboard",
                     copiedAt: ago(0.2), sourceApp: "Safari", sourceBundleID: "com.apple.Safari"),
            ClipItem(kind: .code, text: "func greeting(for name: String) -> String {\n    \"Hello, \\(name)!\"\n}",
                     copiedAt: ago(3), sourceApp: "Xcode", sourceBundleID: "com.apple.dt.Xcode"),
            ClipItem(kind: .text, text: "Meet at the station café at 10:30 on Saturday? I'll bring the tickets.",
                     copiedAt: ago(9), sourceApp: "Messages", sourceBundleID: "com.apple.MobileSMS"),
            ClipItem(kind: .color, text: "#2D6E47",
                     copiedAt: ago(16), sourceApp: "Visual Studio Code", sourceBundleID: "com.microsoft.VSCode"),
            ClipItem(kind: .image, text: "", imageFile: imageName, pixelWidth: width, pixelHeight: height,
                     copiedAt: ago(28), sourceApp: "Preview", sourceBundleID: "com.apple.Preview"),
            ClipItem(kind: .text, text: "221 Pine Street, Apt 4\nSan Francisco, CA 94104",
                     copiedAt: ago(52), sourceApp: "Mail", sourceBundleID: "com.apple.mail"),
            ClipItem(kind: .file, text: file.path, filePaths: [file.path],
                     copiedAt: ago(95), sourceApp: "Finder", sourceBundleID: "com.apple.finder"),
            ClipItem(kind: .text, text: "Weekend ideas: the farmers market, a long walk by the river, finish the puzzle.",
                     copiedAt: ago(180), sourceApp: "Notes", sourceBundleID: "com.apple.Notes"),
            ClipItem(kind: .text, text: "Thanks so much! Talk soon,\nSam",
                     copiedAt: ago(60 * 24), sourceApp: "Mail", sourceBundleID: "com.apple.mail", pinboardID: board.id),
        ]
        if let data = try? JSONEncoder().encode(LibraryFile(items: items, pinboards: [board])) {
            try? data.write(to: dir.appendingPathComponent("library.json"))
        }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.graftandcraft.openclipboard.demo.\(UUID().uuidString)"))
        let suite = "app.graftandcraft.openclipboard.demo"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return ClipboardStore(pasteboard: pasteboard, directory: dir, defaults: defaults, frontmostApp: { (nil, nil) })
    }

    /// A drawn "photo" (hills at sunset), so the demo needs no image files of its own.
    private static func photo() -> (Data, Int, Int) {
        let width = 1600, height = 1000
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let size = CGSize(width: width, height: height)
        NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.78, blue: 0.55, alpha: 1),
                            NSColor(srgbRed: 0.93, green: 0.52, blue: 0.47, alpha: 1),
                            NSColor(srgbRed: 0.42, green: 0.36, blue: 0.62, alpha: 1)])!
            .draw(in: CGRect(origin: .zero, size: size), angle: 90)
        NSColor(srgbRed: 1, green: 0.93, blue: 0.75, alpha: 1).setFill()
        NSBezierPath(ovalIn: CGRect(x: 980, y: 380, width: 220, height: 220)).fill()
        for (i, tone) in [(0.36, 0.34, 0.52), (0.22, 0.30, 0.40), (0.13, 0.22, 0.27)].enumerated() {
            let base = CGFloat(420 - i * 120)
            let hill = NSBezierPath()
            hill.move(to: CGPoint(x: 0, y: 0))
            hill.line(to: CGPoint(x: 0, y: base))
            hill.curve(to: CGPoint(x: CGFloat(width), y: base - 60),
                       controlPoint1: CGPoint(x: CGFloat(width) * 0.3, y: base + 180 - CGFloat(i) * 40),
                       controlPoint2: CGPoint(x: CGFloat(width) * 0.65, y: base - 160))
            hill.line(to: CGPoint(x: CGFloat(width), y: 0))
            hill.close()
            NSColor(srgbRed: tone.0, green: tone.1, blue: tone.2, alpha: 1).setFill()
            hill.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return (rep.representation(using: .png, properties: [:]) ?? Data(), width, height)
    }
}
