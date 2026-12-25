import AppKit

/// `SpaceBack --selftest`: measures and clears a made-up home folder. The person's own files aren't touched.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.spaceback")
        t.check("reads the disk", Space.disk().map { $0.size > 0 && $0.free > 0 && $0.free < $0.size } == true)
        t.inTempFolder { dir in
            let home = dir.appendingPathComponent("home"), bin = dir.appendingPathComponent("bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            @MainActor func put(_ path: String, _ megabytes: Int, daysOld: Double = 0) throws {
                let url = home.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data((0..<megabytes * 1_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: url)
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysOld * 86_400)], ofItemAtPath: url.path)
            }
            try put("Library/Caches/com.example.music/a.bin", 3)
            try put("Library/Caches/com.example.open/a.bin", 2)
            try put("Library/Caches/com.apple.Safari/a.bin", 2)
            try put("Library/Caches/tiny/a.bin", 0)
            try put("Library/Developer/Xcode/DerivedData/App/x.o", 4)
            try put(".npm/_cacache/x", 2)
            try put(".cache/huggingface/m", 2)
            try put("Downloads/Old.dmg", 2, daysOld: 60)
            try put("Downloads/Letter.pdf", 2, daysOld: 60)
            try put("Documents/Thesis/book.txt", 5)

            // Sizes agree with `du`, also with a second name for one file and an empty stretch.
            try FileManager.default.linkItem(at: home.appendingPathComponent("Documents/Thesis/book.txt"), to: home.appendingPathComponent("Documents/Thesis/again.txt"))
            FileManager.default.createFile(atPath: home.appendingPathComponent("Documents/hole").path, contents: nil)
            truncate(home.appendingPathComponent("Documents/hole").path, 500_000_000)
            let du = Process(), pipe = Pipe()
            du.executableURL = URL(fileURLWithPath: "/usr/bin/du")
            du.arguments = ["-sk", home.path]
            du.standardOutput = pipe
            try du.run(); du.waitUntilExit()
            let kilobytes = Int64(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\t").first ?? "") ?? 0
            t.check("measures the same as du", abs(Space.measure(home).bytes / 1024 - kilobytes) <= 8, "\(Space.measure(home).bytes / 1024) and \(kilobytes)")

            t.check("knows whose cache it is", Space.isOpen("Google", running: ["com.google.Chrome"]) && Space.isOpen("com.spotify.client.ShipIt", running: ["com.spotify.client"]) && Space.isOpen("Figma", running: ["com.figma.Desktop", "Figma"])
                    && !Space.isOpen("Homebrew", running: ["com.google.Chrome"]) && !Space.isOpen("com.spot", running: ["com.spotify.client"]))
            var open: Set<String> = ["com.example.open"]
            let suite = "app.graftandcraft.spaceback.selftest", settings = UserDefaults(suiteName: suite)!
            defer { settings.removePersistentDomain(forName: suite) }
            settings.removePersistentDomain(forName: suite)
            let model = SpaceModel(home: home, trash: { try FileManager.default.moveItem(at: $0, to: bin.appendingPathComponent(UUID().uuidString)) }, running: { open }, settings: settings)
            // The date a file was added can't be set, so the installer's age is checked with a later "now".
            let later = Space.leftovers(home: home, running: open, downloads: true, now: Date(timeIntervalSinceNow: 40 * 86_400))
            t.check("doesn't look in Downloads unasked", !Space.leftovers(home: home, running: open, downloads: false, now: Date(timeIntervalSinceNow: 40 * 86_400)).contains { $0.id == "installers" })
            t.equal("finds an old installer, not a letter", later.first { $0.id == "installers" }?.items.map(\.name) ?? [], ["Old.dmg"])
            t.check("a new installer isn't offered", !Space.leftovers(home: home, running: [], downloads: true).contains { $0.id == "installers" })
            model.scan()
            t.wait { !model.isLooking }
            @MainActor func items(_ id: String) -> [String] { model.kinds.first { $0.id == id }?.items.map { $0.url.lastPathComponent } ?? [] }
            t.equal("finds app caches, not macOS's own or tiny ones", items("caches"), ["com.example.music", "com.example.open"])
            t.equal("finds Xcode's builds", items("xcode"), ["DerivedData"])
            t.equal("finds command-line downloads", Set(items("tools")), ["_cacache", "huggingface"])
            t.equal("ticks caches of closed apps only", Set(model.chosenItems.map(\.url.lastPathComponent)), ["com.example.music", "DerivedData"])

            let window = t.open(SpaceView(model: model, chooseFolder: {}), size: CGSize(width: 600, height: 900))
            t.check("asks before Downloads", !model.looksInDownloads)
            t.press("Look in Downloads", in: window)
            t.wait { !model.isLooking }
            t.check("remembers the answer", model.looksInDownloads && settings.bool(forKey: "looksInDownloads"))
            t.press("Show items in App caches", in: window)
            t.press("Command-line downloads", in: window)
            t.equal("a tick chooses the whole kind", model.chosenItems.count, 4)
            t.press("Command-line downloads", in: window)
            t.equal("and leaves it again", model.chosenItems.count, 2)
            open.insert("com.example.music")   // opened after measuring
            t.press("Move to Trash", in: window)
            t.wait { !model.isLooking }
            t.check("moves what was chosen", !FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Developer/Xcode/DerivedData").path) && (try? FileManager.default.contentsOfDirectory(atPath: bin.path).count) == 1)
            t.check("leaves the cache of an app opened meanwhile", FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.example.music/a.bin").path))
            t.check("says so", model.note?.contains("Left alone") == true, model.note ?? "")
            t.check("never touches documents", FileManager.default.fileExists(atPath: home.appendingPathComponent("Documents/Thesis/book.txt").path))

            t.press("Folders", in: window)
            t.wait { !model.isMeasuring && !model.items.isEmpty }
            t.equal("folders are sorted by size", model.items.first?.name ?? "", "Library")
            model.look(home.appendingPathComponent("Documents"))
            t.wait { !model.isMeasuring && !model.items.isEmpty }
            t.equal("goes into a folder", model.items.map(\.name), ["Thesis", "hole"])
            t.equal("and shows the way back", model.trail.map(\.lastPathComponent), ["home", "Documents"])
            t.press("Home", in: window)
            t.equal("Home goes back", model.folder?.path ?? "", home.path)
            window.close()

            // The real Trash, once, and out again.
            let file = dir.appendingPathComponent("spaceback-selftest-\(getpid()).txt")
            try "x".write(to: file, atomically: true, encoding: .utf8)
            var gone: NSURL?
            try FileManager.default.trashItem(at: file, resultingItemURL: &gone)
            t.check("macOS's Trash takes files", gone != nil && !FileManager.default.fileExists(atPath: file.path))
            if let gone { try FileManager.default.removeItem(at: gone as URL) }
        }
        return t.finish()
    }
}
