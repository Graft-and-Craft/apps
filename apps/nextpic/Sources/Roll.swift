import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The pictures of one folder, and the one in view.
@MainActor
final class Roll: ObservableObject {
    enum Order: String, CaseIterable, Identifiable {
        case name = "Name", newest = "Newest first", oldest = "Oldest first"
        var id: String { rawValue }
    }
    @Published private(set) var pictures: [URL] = []
    @Published private(set) var at = 0
    @Published private(set) var image: CGImage?
    /// Moving pictures (GIF, animated WebP): AppKit plays these itself.
    @Published private(set) var moving: NSImage?
    @Published private(set) var problem: String?
    @Published private(set) var details = ""
    /// Quarter turns, for looking only: the file stays as it is.
    @Published var turns = 0
    @Published var zoom: CGFloat = 1
    @Published var order: Order { didSet { UserDefaults.standard.set(order.rawValue, forKey: "order"); resort() } }
    /// Moved to the Trash in this session, newest last.
    @Published private(set) var trashed: [(from: URL, to: URL, index: Int)] = []
    private var folder: URL?
    private var ready: [URL: CGImage] = [:]
    private var loading: Set<URL> = []
    /// Longest side to decode for fitting a window; zooming in reads the full picture.
    private let screenSide = 2 * max(1440, NSScreen.screens.map { max($0.frame.width, $0.frame.height) }.max() ?? 1440)
    private var isFull = false

    init(order: Order? = nil) { self.order = order ?? UserDefaults.standard.string(forKey: "order").flatMap(Order.init) ?? .name }

    var current: URL? { pictures.indices.contains(at) ? pictures[at] : nil }
    var position: String { pictures.isEmpty ? "" : "\((at + 1).formatted()) of \(pictures.count.formatted())" }

    nonisolated static func isPicture(_ url: URL) -> Bool {
        guard !url.lastPathComponent.hasPrefix("."), let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image)
    }

    /// One picture opens its folder; a folder opens at its first; several show just those.
    func open(_ urls: [URL]) {
        problem = nil
        ready = [:]
        var isFolder: ObjCBool = false
        guard let first = urls.first else { return }
        FileManager.default.fileExists(atPath: first.path, isDirectory: &isFolder)
        if urls.count > 1 {
            folder = nil
            pictures = sorted(urls.filter(Self.isPicture))
            at = 0
        } else {
            folder = isFolder.boolValue ? first : first.deletingLastPathComponent()
            let inside = list()
            pictures = inside.isEmpty && !isFolder.boolValue ? [first] : inside
            if !isFolder.boolValue, !pictures.contains(where: { same($0, first) }) { pictures = sorted(pictures + [first]) }
            at = isFolder.boolValue ? 0 : pictures.firstIndex { same($0, first) } ?? 0
        }
        if pictures.isEmpty { problem = "There are no pictures in \(first.lastPathComponent)." }
        show()
    }

    private func same(_ a: URL, _ b: URL) -> Bool { a.lastPathComponent == b.lastPathComponent && a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path }

    private func list() -> [URL] {
        guard let folder else { return pictures }
        do {
            return sorted(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey]).filter(Self.isPicture))
        } catch {
            problem = "macOS didn't let NextPic see the other pictures in \(folder.lastPathComponent). Allow it in System Settings, Privacy & Security, Files & Folders."
            return []
        }
    }

    private func sorted(_ urls: [URL]) -> [URL] {
        let byName = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard order != .name else { return byName }
        let dates = Dictionary(uniqueKeysWithValues: Set(urls).map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) })
        return byName.enumerated().sorted { a, b in
            let x = dates[a.element]!, y = dates[b.element]!
            return x == y ? a.offset < b.offset : order == .newest ? x > y : x < y
        }.map(\.element)
    }

    private func resort() {
        let here = current
        pictures = sorted(pictures)
        at = here.flatMap(pictures.firstIndex) ?? 0
    }

    /// Pictures added or removed meanwhile, for when the app comes back to the front.
    func refresh() {
        guard folder != nil, problem == nil, !pictures.isEmpty else { return }
        let now = list()
        guard now != pictures, !now.isEmpty else { return }
        let here = current, old = at
        pictures = now
        at = here.flatMap(now.firstIndex) ?? min(old, now.count - 1)
        if current != here { show() }
    }

    func step(_ by: Int) {
        guard pictures.count > 1 else { return }
        at = (at + by + pictures.count) % pictures.count
        show()
    }
    func go(to index: Int) { if pictures.indices.contains(index) { at = index; show() } }

    // MARK: Reading

    /// The picture turned the way the camera was held, at most `side` pixels long.
    nonisolated static func read(_ url: URL, side: CGFloat?) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            // SVG and a few others that only AppKit reads.
            guard let image = NSImage(contentsOf: url) else { return nil }
            var box = CGRect(origin: .zero, size: image.size)
            if max(box.width, box.height) < 1200, image.representations.first?.pixelsWide == 0 || url.pathExtension.lowercased() == "svg" { let k = 1200 / max(1, max(box.width, box.height)); box.size = CGSize(width: box.width * k, height: box.height * k) }
            return image.cgImage(forProposedRect: &box, context: nil, hints: nil)
        }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let full = max(info?[kCGImagePropertyPixelWidth] as? CGFloat ?? 0, info?[kCGImagePropertyPixelHeight] as? CGFloat ?? 0)
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(side ?? .greatestFiniteMagnitude, full > 0 ? full : 20_000),
        ] as CFDictionary)
    }

    nonisolated static func describe(_ url: URL) -> String {
        var parts: [String] = []
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
            let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            parts.append(turned ? "\(h) × \(w)" : "\(w) × \(h)")
            if let taken = (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
                if let d = f.date(from: taken) { parts.append("taken \(d.formatted(date: .abbreviated, time: .shortened))") }
            }
        }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize { parts.insert(byteText(Int64(size)), at: min(1, parts.count)) }
        return parts.joined(separator: ", ")
    }

    private func show() {
        turns = 0; zoom = 1; isFull = false; moving = nil; details = ""
        guard let url = current else { image = nil; return }
        problem = nil
        if let hit = ready[url] { image = hit } else { load(url) }
        DispatchQueue.global(qos: .userInitiated).async {
            let text = Self.describe(url)
            let moves = CGImageSourceCreateWithURL(url as CFURL, nil).map { CGImageSourceGetCount($0) > 1 && ["gif", "webp", "png"].contains(url.pathExtension.lowercased()) } ?? false
            DispatchQueue.main.async { [self] in
                guard current == url else { return }
                details = text
                if moves { moving = NSImage(contentsOf: url) }
            }
        }
        // Have the neighbours ready, so the arrow keys answer at once.
        for step in [1, -1, 2] where pictures.count > abs(step) { load(pictures[(at + step + pictures.count) % pictures.count]) }
        let near = Set((-2...2).map { pictures[((at + $0) % pictures.count + pictures.count) % pictures.count] })
        ready = ready.filter { near.contains($0.key) }
    }

    private func load(_ url: URL) {
        guard ready[url] == nil, loading.insert(url).inserted else { return }
        let side = screenSide
        DispatchQueue.global(qos: .userInitiated).async {
            let picture = Self.read(url, side: side)
            DispatchQueue.main.async { [self] in
                loading.remove(url)
                ready[url] = picture
                guard current == url else { return }
                image = picture
                if picture == nil { problem = "\(url.lastPathComponent) can't be read. It may be damaged, or not finished downloading." }
            }
        }
    }

    func zoom(by factor: CGFloat) {
        zoom = min(40, max(1, zoom * factor))
        guard zoom > 1, !isFull, let url = current else { return }
        isFull = true
        DispatchQueue.global(qos: .userInitiated).async {
            let full = Self.read(url, side: nil)
            DispatchQueue.main.async { [self] in if current == url, let full { image = full } }
        }
    }

    // MARK: Files

    func trash() {
        guard let url = current else { return }
        do {
            var to: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &to)
            if let to { trashed.append((url, to as URL, at)) }
            pictures.remove(at: at)
            if pictures.isEmpty { image = nil; moving = nil; details = ""; problem = "No pictures left in this folder." } else { at = min(at, pictures.count - 1); show() }
        } catch { problem = "Couldn't move it to the Trash: \(error.localizedDescription)" }
    }

    func putBack() {
        guard let last = trashed.last else { return }
        do {
            try FileManager.default.moveItem(at: last.to, to: last.from)
            trashed.removeLast()
            pictures.insert(last.from, at: min(last.index, pictures.count))
            at = min(last.index, pictures.count - 1)
            show()
        } catch { problem = "Couldn't put \(last.from.lastPathComponent) back: \(error.localizedDescription)" }
    }

    /// Makes Finder open pictures here. macOS asks the person to confirm each kind.
    static let kinds: [UTType] = [.jpeg, .png, .heic, .webP, .gif, .tiff, .bmp]
}
