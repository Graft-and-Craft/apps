import AppKit

/// Something that can go: a folder or file, and what happens when it does.
struct Leftover: Identifiable, Equatable {
    let url: URL
    let name: String
    let bytes: Int64
    /// The app it belongs to is open, so it's left alone.
    var isInUse = false
    var id: String { url.path }
}

/// One kind of leftover, with the reason it's safe.
struct Kind: Identifiable {
    let id: String
    let title: String
    /// What's lost, in words: always something the Mac gets back by itself.
    let after: String
    var items: [Leftover]
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

enum Space {
    struct Disk: Equatable { let size: Int64, free: Int64, clearable: Int64 }

    static func disk() -> Disk? {
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let size = v.volumeTotalCapacity, let free = v.volumeAvailableCapacity else { return nil }
        return Disk(size: Int64(size), free: Int64(free), clearable: max(0, (v.volumeAvailableCapacityForImportantUsage ?? 0) - Int64(free)))
    }

    /// Space taken on the disk, not the length of the files: empty stretches and files kept in iCloud count as
    /// nothing, and a file with two names counts once. Stays on one disk.
    static func measure(_ url: URL, stopped: () -> Bool = { false }) -> (bytes: Int64, closed: Int) {
        var bytes: Int64 = 0, closed = 0, seen = Set<UInt64>()
        guard let path = strdup(url.path) else { return (0, 0) }
        defer { free(path) }
        var list: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let walk = fts_open(&list, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return (0, 1) }
        defer { fts_close(walk) }
        var n = 0
        while let e = fts_read(walk) {
            n += 1
            if n % 512 == 0, stopped() { break }
            switch Int32(e.pointee.fts_info) {
            case FTS_F, FTS_SL, FTS_D, FTS_DEFAULT:
                guard let s = e.pointee.fts_statp?.pointee else { continue }
                if Int32(e.pointee.fts_info) != FTS_D, s.st_nlink > 1, !seen.insert(s.st_ino).inserted { continue }
                bytes += Int64(s.st_blocks) * 512
            case FTS_DNR, FTS_ERR, FTS_NS: closed += 1
            default: continue
            }
        }
        return (bytes, closed)
    }

    private static func children(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey, .addedToDirectoryDateKey, .isSymbolicLinkKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true }
    }

    /// Everything SpaceBack may offer. Nothing outside these places is ever moved.
    static func leftovers(home: URL, running: Set<String>, downloads: Bool, now: Date = Date(), appName: (String) -> String? = Space.appName, stopped: @escaping () -> Bool = { false }) -> [Kind] {
        func at(_ path: String) -> URL { home.appendingPathComponent(path) }
        func item(_ url: URL, _ name: String, inUse: Bool = false) -> (URL, String, Bool)? { FileManager.default.fileExists(atPath: url.path) ? (url, name, inUse) : nil }
        let xcode = running.contains("com.apple.dt.Xcode")
        let caches = children(at("Library/Caches")).compactMap { url -> (URL, String, Bool)? in
            let id = url.lastPathComponent
            // macOS's own caches are its to manage, and it guards most of them.
            guard !id.hasPrefix("."), !id.lowercased().hasPrefix("com.apple."), !["CloudKit", "FamilyCircle", "GeoServices", "PassKit", "askpermissiond", "Animoji"].contains(id) else { return nil }
            return (url, tools[id] ?? appName(id) ?? id, isOpen(id, running: running))
        }
        let commandLine = [(".npm/_cacache", "npm"), (".gradle/caches", "Gradle"), (".cargo/registry", "Cargo"), ("go/pkg/mod", "Go modules"), (".cocoapods/repos", "CocoaPods"), (".bun/install/cache", "Bun"), (".nuget/packages", "NuGet"), (".pub-cache/hosted", "Dart and Flutter")]
            .compactMap { item(at($0.0), $0.1) } + children(at(".cache")).map { ($0, tools[$0.lastPathComponent] ?? $0.lastPathComponent, false) }
        let month: TimeInterval = 30 * 86_400
        // macOS asks the person before an app may look in Downloads, so SpaceBack looks only once they've chosen to.
        let installers = (downloads ? children(at("Downloads")) : []).filter { url in
            let v = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            let date = v?.addedToDirectoryDate ?? v?.contentModificationDate ?? now
            return ["dmg", "pkg", "xip", "mpkg"].contains(url.pathExtension.lowercased()) && now.timeIntervalSince(date) > month
        }.map { ($0, $0.lastPathComponent, false) }
        let xcodeItems = [item(at("Library/Developer/Xcode/DerivedData"), "Builds and indexes", inUse: xcode), item(at("Library/Developer/CoreSimulator/Caches"), "Simulator caches", inUse: xcode)].compactMap { $0 }
            + ["iOS", "watchOS", "tvOS", "visionOS"].compactMap { item(at("Library/Developer/Xcode/\($0) DeviceSupport"), "Files for connected \($0) devices", inUse: xcode) }
        let plan: [(String, String, String, [(URL, String, Bool)])] = [
            ("caches", "App caches", "Apps fill these again as they need them. The first start after may be slower.", caches),
            ("xcode", "Xcode leftovers", "Xcode makes these again the next time you build or connect a device.", xcodeItems),
            ("tools", "Command-line downloads", "npm, pip, Cargo and others download again what a project needs.", commandLine),
            ("installers", "Installers in Downloads", "Disk images and packages you got more than 30 days ago. The apps you installed stay.", installers),
            ("logs", "Logs", "Notes that apps keep about their own work, for finding problems.", children(at("Library/Logs")).map { ($0, $0.lastPathComponent, false) }),
        ]
        // Measuring many folders at once is several times faster on an SSD.
        let work = plan.enumerated().flatMap { k, p in p.3.map { (k, $0) } }
        var sizes = [Int64](repeating: 0, count: work.count)
        sizes.withUnsafeMutableBufferPointer { out in
            let out = UncheckedBox(out)
            DispatchQueue.concurrentPerform(iterations: work.count) { i in if !stopped() { out.value[i] = measure(work[i].1.0, stopped: stopped).bytes } }
        }
        return plan.enumerated().compactMap { k, p in
            let items = work.indices.filter { work[$0].0 == k && sizes[$0] >= 1_000_000 }.map { Leftover(url: work[$0].1.0, name: work[$0].1.1, bytes: sizes[$0], isInUse: work[$0].1.2) }.sorted { $0.bytes > $1.bytes }
            return items.isEmpty ? nil : Kind(id: p.0, title: p.1, after: p.2, items: items)
        }.sorted { $0.bytes > $1.bytes }
    }
    private struct UncheckedBox: @unchecked Sendable { let value: UnsafeMutableBufferPointer<Int64>; init(_ v: UnsafeMutableBufferPointer<Int64>) { value = v } }

    /// Whether an open app owns this cache folder. `running` holds bundle ids and names: some apps use one, some the other.
    static func isOpen(_ folder: String, running: Set<String>) -> Bool {
        let owners = ["Google": ["com.google.Chrome"], "Firefox": ["org.mozilla.firefox"], "Mozilla": ["org.mozilla.firefox"], "BraveSoftware": ["com.brave.Browser"], "Microsoft Edge": ["com.microsoft.edgemac"], "JetBrains": ["com.jetbrains"]]
        if let ids = owners[folder] { return running.contains { app in ids.contains { app.hasPrefix($0) } } }
        return running.contains { $0 == folder || folder.hasPrefix($0 + ".") }
    }

    private static let tools = ["Homebrew": "Homebrew", "pip": "pip", "uv": "uv", "Yarn": "Yarn", "pnpm": "pnpm", "node-gyp": "node-gyp", "ms-playwright": "Playwright browsers", "huggingface": "Hugging Face models", "go-build": "Go builds",
                                "org.swift.swiftpm": "Swift packages", "typescript": "TypeScript", "CocoaPods": "CocoaPods", "electron": "Electron", "puppeteer": "Puppeteer browsers", "Google": "Google Chrome", "pypoetry": "Poetry"]

    /// "com.spotify.client" is Spotify, also when it's "com.spotify.client.ShipIt".
    static func appName(_ id: String) -> String? {
        var id = id
        while id.contains(".") {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url.deletingPathExtension().lastPathComponent }
            id = (id as NSString).deletingPathExtension
        }
        return nil
    }

    /// What's in a folder, largest first.
    static func contents(_ folder: URL, stopped: @escaping () -> Bool = { false }) -> (items: [Leftover], closed: Int) {
        let urls = children(folder)
        var sizes = [Int64](repeating: 0, count: urls.count), closed = [Int64](repeating: 0, count: urls.count)
        sizes.withUnsafeMutableBufferPointer { a in closed.withUnsafeMutableBufferPointer { b in
            let a = UncheckedBox(a), b = UncheckedBox(b)
            DispatchQueue.concurrentPerform(iterations: urls.count) { i in
                if stopped() { return }
                let m = measure(urls[i], stopped: stopped)
                a.value[i] = m.bytes; b.value[i] = Int64(m.closed)
            }
        } }
        return (urls.indices.map { Leftover(url: urls[$0], name: urls[$0].lastPathComponent, bytes: sizes[$0]) }.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }, Int(closed.reduce(0, +)))
    }
}

@MainActor
final class SpaceModel: ObservableObject {
    enum Page: String, CaseIterable, Identifiable { case safe = "Safe to clear", folders = "Folders"; var id: String { rawValue } }
    @Published var page: Page = .safe { didSet { if page == .folders, folder == nil { look(home) } } }
    @Published private(set) var disk: Space.Disk?
    @Published private(set) var kinds: [Kind] = []
    @Published private(set) var chosen: Set<String> = []
    @Published private(set) var isLooking = false
    @Published private(set) var note: String?
    @Published var open: Set<String> = []
    // Folders
    @Published private(set) var folder: URL?
    @Published private(set) var items: [Leftover] = []
    @Published private(set) var closed = 0
    @Published private(set) var isMeasuring = false
    /// Whether the person has asked for old installers.
    @Published private(set) var looksInDownloads: Bool
    let home: URL
    private let settings: UserDefaults
    private let trash: (URL) throws -> Void
    private let running: () -> Set<String>
    private var visit = 0

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) },
         running: @escaping () -> Set<String> = { Set(NSWorkspace.shared.runningApplications.flatMap { [$0.bundleIdentifier, $0.localizedName].compactMap { $0 } }) }, settings: UserDefaults = .standard) {
        looksInDownloads = settings.bool(forKey: "looksInDownloads"); self.settings = settings
        self.home = home; self.trash = trash; self.running = running
    }

    func lookInDownloads() { looksInDownloads = true; settings.set(true, forKey: "looksInDownloads"); scan() }

    func scan() {
        guard !isLooking else { return }
        isLooking = true
        disk = Space.disk()
        let home = home, running = running(), downloads = looksInDownloads
        DispatchQueue.global(qos: .userInitiated).async {
            let kinds = Space.leftovers(home: home, running: running, downloads: downloads)
            DispatchQueue.main.async { [self] in
                isLooking = false
                self.kinds = kinds
                // Nothing is ticked for the person except caches; downloads and tools are theirs to decide.
                chosen = Set(kinds.filter { $0.id == "caches" || $0.id == "xcode" }.flatMap(\.items).filter { !$0.isInUse }.map(\.id))
            }
        }
    }

    /// For the screenshot.
    func show(_ kinds: [Kind], disk: Space.Disk, chosen: Set<String>, open: Set<String>) { self.kinds = kinds; self.disk = disk; self.chosen = chosen; self.open = open }

    var chosenItems: [Leftover] { kinds.flatMap(\.items).filter { chosen.contains($0.id) && !$0.isInUse } }
    var chosenBytes: Int64 { chosenItems.reduce(0) { $0 + $1.bytes } }

    func toggle(_ item: Leftover) { if item.isInUse { return }; if chosen.remove(item.id) == nil { chosen.insert(item.id) } }
    func isOn(_ kind: Kind) -> Bool { let free = kind.items.filter { !$0.isInUse }; return !free.isEmpty && free.allSatisfy { chosen.contains($0.id) } }
    func toggle(_ kind: Kind) {
        let ids = kind.items.filter { !$0.isInUse }.map(\.id)
        if isOn(kind) { chosen.subtract(ids) } else { chosen.formUnion(ids) }
    }

    func clear() {
        let now = running()
        var moved: Int64 = 0, failed: [String] = []
        for item in chosenItems {
            // The app may have been opened since the scan.
            if item.url.deletingLastPathComponent().lastPathComponent == "Caches", Space.isOpen(item.url.lastPathComponent, running: now) { failed.append(item.name); continue }
            do { try trash(item.url); moved += item.bytes } catch { failed.append(item.name) }
        }
        note = "Moved \(byteText(moved)) to the Trash. Empty the Trash to get the space back." + (failed.isEmpty ? "" : " Left alone, because macOS or an open app needs \(failed.count == 1 ? "it" : "them"): \(failed.prefix(3).joined(separator: ", "))\(failed.count > 3 ? " and \(failed.count - 3) more" : "").")
        scan()
    }

    // MARK: Folders

    func look(_ url: URL) {
        visit += 1
        let mine = visit
        folder = url; items = []; closed = 0; isMeasuring = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Space.contents(url)
            DispatchQueue.main.async { [self] in
                guard mine == visit else { return }
                isMeasuring = false; items = found.items; closed = found.closed
            }
        }
    }
    /// From the start folder down to the one in view.
    var trail: [URL] {
        guard let folder else { return [] }
        var out = [folder]
        while let up = out.first, up.path != home.path, up.path != "/", up.path.hasPrefix(home.path + "/") || !folder.path.hasPrefix(home.path) { out.insert(up.deletingLastPathComponent(), at: 0) }
        return out
    }
}
