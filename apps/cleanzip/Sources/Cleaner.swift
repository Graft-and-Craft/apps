import AppKit

/// The work: make a zip, clean a zip, clean a folder or disk.
enum Cleaner {
    /// "Photos.zip", "Photos 2.zip" if that's taken.
    static func free(_ folder: URL, _ name: String, _ ext: String) -> URL {
        var url = folder.appendingPathComponent("\(name).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(name) \(n).\(ext)"); n += 1 }
        return url
    }

    struct Stopped: Error {}

    /// Every name in a folder, sorted. Foundation's own listing leaves out "._" files, which are the point here.
    static func names(in folder: URL) throws -> [String] {
        guard let dir = opendir(folder.path) else { throw ZipError.cantRead(folder.lastPathComponent) }
        defer { closedir(dir) }
        var names: [String] = []
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
            if name != ".", name != ".." { names.append(name) }
        }
        return names.sorted()
    }

    /// Makes one zip from files and folders, next to the first. Returns it and how many Mac-only files were left out.
    static func zip(_ items: [URL], to target: URL? = nil, progress: @escaping (Double) -> Void = { _ in }, stopped: @escaping () -> Bool = { false }) throws -> (url: URL, leftOut: Int, files: Int) {
        let fm = FileManager.default
        let base = items.count == 1 ? (isPlainFolder(items[0]) ? items[0].lastPathComponent : items[0].deletingPathExtension().lastPathComponent) : "Archive"
        let target = target ?? free(items[0].deletingLastPathComponent(), base, "zip")
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        var list: [(path: String, url: URL, info: URLResourceValues)] = [], leftOut = 0, total: Int64 = 0, taken = Set<String>()
        func walk(_ url: URL, _ path: String) throws {
            if stopped() { throw Stopped() }
            let info = try url.resourceValues(forKeys: Set(keys))
            let isFolder = info.isDirectory == true && info.isSymbolicLink != true
            list.append((path + (isFolder ? "/" : ""), url, info))
            total += Int64(info.fileSize ?? 0)
            guard isFolder else { return }
            for name in try names(in: url) {
                if MacJunk.isJunk(name) { leftOut += 1 } else { try walk(url.appendingPathComponent(name), path + "/" + name) }
            }
        }
        for item in items where !MacJunk.isJunk(item.lastPathComponent) {
            // Two files with the same name from different folders both go in.
            var name = item.lastPathComponent, n = 2
            while !taken.insert(name.lowercased()).inserted {
                let ext = item.pathExtension
                name = item.deletingPathExtension().lastPathComponent + " \(n)" + (ext.isEmpty ? "" : ".\(ext)"); n += 1
            }
            try walk(item, name)
        }
        guard !list.isEmpty else { throw ZipError.cantRead(items.first?.lastPathComponent ?? "the files") }
        // Written under another name first, so a zip that's there is always whole.
        let draft = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).part")
        do {
            let writer = try ZipWriter(draft)
            var done: Int64 = 0
            for (path, url, info) in list {
                let mode = ((try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.uint16Value ?? 0o644) & 0o777
                let link = info.isSymbolicLink == true ? try fm.destinationOfSymbolicLink(atPath: url.path) : nil
                try writer.add(path: path, file: path.hasSuffix("/") || link != nil ? nil : url, link: link, mode: mode, date: info.contentModificationDate ?? Date()) { n in
                    if stopped() { throw Stopped() }
                    done += n
                    progress(Double(done) / Double(max(1, total)))
                }
            }
            try writer.finish()
            try fm.moveItem(at: draft, to: target)
        } catch {
            try? fm.removeItem(at: draft)
            throw error
        }
        return (target, leftOut, list.filter { !$0.path.hasSuffix("/") }.count)
    }

    static func isPlainFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

    /// A copy without the Mac-only files, next to the original. nil when there are none.
    static func cleanZip(_ url: URL, progress: @escaping (Double) -> Void = { _ in }, stopped: @escaping () -> Bool = { false }) throws -> (url: URL, leftOut: Int)? {
        let reader = try ZipReader(url), n = reader.junk.count
        guard n > 0 else { return nil }
        let target = free(url.deletingLastPathComponent(), url.deletingPathExtension().lastPathComponent + " clean", "zip")
        let draft = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).part")
        do {
            try reader.clean(to: draft) { if stopped() { throw Stopped() }; progress($0) }
            try FileManager.default.moveItem(at: draft, to: target)
        } catch { try? FileManager.default.removeItem(at: draft); throw error }
        return (target, n)
    }

    /// Mac-only files in a folder or on a disk. Apps and other packages keep theirs: they can be part of a signature.
    static func junk(in folder: URL, stopped: () -> Bool = { false }) -> (files: [URL], bytes: Int64) {
        var files: [URL] = [], bytes: Int64 = 0
        func walk(_ folder: URL) {
            for name in (try? names(in: folder)) ?? [] {
                if stopped() { return }
                // A disk's own Trash and index are the system's to manage.
                if [".Trashes", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems"].contains(name) { continue }
                let url = folder.appendingPathComponent(name)
                let info = try? url.resourceValues(forKeys: [.isPackageKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
                if name == ".DS_Store" || name == "__MACOSX" || isLeftover(url) {
                    files.append(url)
                    bytes += Int64(info?.fileSize ?? 0)
                } else if info?.isDirectory == true, info?.isSymbolicLink != true, info?.isPackage != true { walk(url) }
            }
        }
        walk(folder)
        return (files, bytes)
    }

    /// A "._name" file, checked by what's in it: someone could have named their own file that way.
    static func isLeftover(_ url: URL) -> Bool {
        guard url.lastPathComponent.hasPrefix("._"), let f = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? f.close() }
        return (try? f.read(upToCount: 4)) == Data([0x00, 0x05, 0x16, 0x07])
    }

    static func remove(_ files: [URL]) -> Int { files.reduce(0) { n, url in
        // On a USB stick, deleting .DS_Store takes its "._.DS_Store" along: gone is what counts.
        try? FileManager.default.removeItem(at: url)
        var info = stat()
        return lstat(url.path, &info) == 0 ? n : n + 1
    } }
}

@MainActor
final class CleanModel: ObservableObject {
    struct Line: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        var url: URL?
    }
    @Published var lines: [Line] = []
    @Published var working: String?
    @Published var progress = 0.0
    /// A folder or disk that was looked through, waiting for a yes.
    @Published var found: (folder: URL, files: [URL], bytes: Int64)?
    private let flag = Flag()
    final class Flag: @unchecked Sendable { private let lock = NSLock(); private var v = false; var isSet: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } } }

    func stop() { flag.isSet = true }

    private func run<T>(_ title: String, _ work: @escaping (_ progress: @escaping (Double) -> Void, _ stopped: @escaping () -> Bool) throws -> T, then: @escaping @MainActor (T) -> Void) {
        guard working == nil else { return }
        working = title; progress = 0; flag.isSet = false
        let flag = flag
        var last = 0.0
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work({ p in if p - last > 0.01 { last = p; DispatchQueue.main.async { self.progress = p } } }, { flag.isSet }) }
            DispatchQueue.main.async { [self] in
                working = nil
                switch result {
                case let .success(value): then(value)
                case .failure(is Cleaner.Stopped): add("Stopped", "Nothing was saved.")
                case let .failure(error): add("That didn't work", error.localizedDescription)
                }
            }
        }
    }

    func add(_ title: String, _ detail: String, _ url: URL? = nil) { lines.insert(Line(title: title, detail: detail, url: url), at: 0) }

    /// Zips are cleaned, anything else is zipped.
    func drop(_ urls: [URL]) {
        found = nil
        let zips = urls.filter { $0.pathExtension.lowercased() == "zip" }
        if zips.count == urls.count, !zips.isEmpty { cleanZips(zips) } else { makeZip(urls) }
    }

    func makeZip(_ urls: [URL]) {
        run("Zipping \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) items")", { try Cleaner.zip(urls, progress: $0, stopped: $1) }) { [self] r in
            let size = (try? r.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            add(r.url.lastPathComponent, "\(r.files) file\(r.files == 1 ? "" : "s"), \(byteText(Int64(size))). " + (r.leftOut == 0 ? "No Mac-only files to leave out." : "Left out \(r.leftOut) Mac-only file\(r.leftOut == 1 ? "" : "s")."), r.url)
        }
    }

    func cleanZips(_ urls: [URL]) {
        run("Cleaning \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) zips")", { p, s in try urls.map { ($0, try Cleaner.cleanZip($0, progress: p, stopped: s)) } }) { [self] results in
            for (url, r) in results {
                if let r { add(r.url.lastPathComponent, "A copy without \(r.leftOut) Mac-only file\(r.leftOut == 1 ? "" : "s"). The original is still there.", r.url) }
                else { add(url.lastPathComponent, "Already clean: it has no Mac-only files.", url) }
            }
        }
    }

    func look(in folder: URL) {
        found = nil
        run("Looking through \(folder.lastPathComponent)", { _, s in let r = Cleaner.junk(in: folder, stopped: s); if s() { throw Cleaner.Stopped() }; return r }) { [self] r in
            if r.files.isEmpty { add(folder.lastPathComponent, "Already clean: it has no Mac-only files.", folder) } else { found = (folder, r.files, r.bytes) }
        }
    }

    func removeFound() {
        guard let f = found else { return }
        found = nil
        run("Cleaning \(f.folder.lastPathComponent)", { _, _ in Cleaner.remove(f.files) }) { [self] n in
            add(f.folder.lastPathComponent, "Deleted \(n) Mac-only file\(n == 1 ? "" : "s")." + (n < f.files.count ? " \(f.files.count - n) couldn't be deleted: the disk may be read-only." : ""), f.folder)
        }
    }
}
