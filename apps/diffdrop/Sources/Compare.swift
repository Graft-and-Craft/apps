import AppKit
import PDFKit
import UniformTypeIdentifiers

/// One side of a comparison, read from disk.
enum Side {
    case text([String])
    case picture(NSImage)
    case other(Int64)

    /// Text in the encoding it was saved in, PDFs and Word files as their words, pictures as pictures.
    static func read(_ url: URL) throws -> Side {
        let size = Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .image) == true, type != .svg, let image = NSImage(contentsOf: url) { return .picture(image) }
        if type == .pdf, let pdf = PDFDocument(url: url), let words = pdf.string, !words.isEmpty { return .text(lines(words)) }
        if ["docx", "doc", "rtf", "odt", "rtfd"].contains(url.pathExtension.lowercased()), let words = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) { return .text(lines(words.string)) }
        guard size < 60_000_000 else { return .other(size) }
        let data = try Data(contentsOf: url)
        if let words = text(data) { return .text(lines(words)) }
        return .other(size)
    }

    static func text(_ data: Data) -> String? {
        if data.isEmpty { return "" }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        if data.prefix(8_000).contains(0) { return nil }   // a zero byte means it isn't text
        let plain = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        return String(data: plain, encoding: .utf8) ?? String(data: plain, encoding: .windowsCP1252)
    }

    static func lines(_ s: String) -> [String] {
        var l = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        if l.last == "" { l.removeLast() }
        return l
    }
}

enum FolderDiff {
    enum State: String { case changed = "Changed", onlyLeft = "Only left", onlyRight = "Only right", same = "Same" }
    struct Item: Identifiable, Equatable {
        let path: String
        let state: State
        var id: String { path }
    }
    /// Folders that are downloads or records, not someone's work.
    static let skipped: Set<String> = [".git", "node_modules", ".DS_Store", ".svn", ".hg", "__pycache__", ".build", "DerivedData"]

    static func files(_ folder: URL) -> [String: URL] {
        var out: [String: URL] = [:]
        func walk(_ folder: URL, _ path: String) {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? [] where !skipped.contains(url.lastPathComponent) {
                let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), name = path + url.lastPathComponent
                if info?.isDirectory == true, info?.isSymbolicLink != true { walk(url, name + "/") } else { out[name] = url }
            }
        }
        walk(folder, "")
        return out
    }

    static func compare(_ a: URL, _ b: URL) -> [Item] {
        let left = files(a), right = files(b)
        return Set(left.keys).union(right.keys).map { path -> Item in
            guard let l = left[path] else { return Item(path: path, state: .onlyRight) }
            guard let r = right[path] else { return Item(path: path, state: .onlyLeft) }
            return Item(path: path, state: same(l, r) ? .same : .changed)
        }.sorted { ($0.state == .same ? 1 : 0, $0.path.lowercased()) < ($1.state == .same ? 1 : 0, $1.path.lowercased()) }
    }

    /// Byte for byte, in pieces, stopping at the first difference.
    static func same(_ a: URL, _ b: URL) -> Bool {
        let x = try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize, y = try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard x == y, let f = try? FileHandle(forReadingFrom: a), let g = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? f.close(); try? g.close() }
        while true {
            let p = (try? f.read(upToCount: 1 << 20)) ?? Data(), q = (try? g.read(upToCount: 1 << 20)) ?? Data()
            if p != q { return false }
            if p.isEmpty { return true }
        }
    }
}

@MainActor
final class CompareModel: ObservableObject {
    struct TextResult { let left: [String], right: [String], rows: [Diff.Row] }
    enum Result {
        case text(TextResult)
        case pictures(NSImage, NSImage)
        case other(Int64, Int64)
        case failed(String)
    }
    @Published private(set) var left: URL?
    @Published private(set) var right: URL?
    @Published private(set) var result: Result?
    @Published private(set) var same = false
    @Published private(set) var folder: [FolderDiff.Item]?
    /// The file chosen from the folder list.
    @Published private(set) var file: String?
    @Published private(set) var isWorking = false
    @Published var ignoreSpaces = false { didSet { if oldValue != ignoreSpaces { reload() } } }
    @Published var onlyChanges = true
    @Published var showsSame = false
    /// Which change is in view, from 0.
    @Published private(set) var at = 0
    private var run = 0

    /// Two things at once, or one at a time: left first, then right.
    func drop(_ urls: [URL]) {
        if urls.count >= 2 { left = urls[0]; right = urls[1] }
        else if let url = urls.first { if left == nil || right != nil { left = url; right = nil } else { right = url } }
        reload()
    }
    func set(_ url: URL, onLeft: Bool) { if onLeft { left = url } else { right = url }; reload() }
    func swap() { (left, right) = (right, left); reload() }
    func clear() { left = nil; right = nil; reload() }

    func reload() {
        run += 1
        result = nil; folder = nil; file = nil; same = false; at = 0
        guard let left, let right else { isWorking = false; return }
        let isFolder = [left, right].map { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true && !NSWorkspace.shared.isFilePackage(atPath: $0.path) }
        if isFolder[0] != isFolder[1] { result = .failed("One is a folder and the other a file. Choose two of the same kind."); return }
        if isFolder[0] {
            isWorking = true
            let mine = run
            DispatchQueue.global(qos: .userInitiated).async {
                let items = FolderDiff.compare(left, right)
                DispatchQueue.main.async { [self] in
                    guard mine == run else { return }
                    isWorking = false
                    folder = items
                    if let first = items.first(where: { $0.state != .same }) { open(first) } else { same = true }
                }
            }
        } else { compare(left, right) }
    }

    func open(_ item: FolderDiff.Item) {
        guard let left, let right else { return }
        file = item.path
        switch item.state {
        case .onlyLeft: compare(left.appendingPathComponent(item.path), nil)
        case .onlyRight: compare(nil, right.appendingPathComponent(item.path))
        default: compare(left.appendingPathComponent(item.path), right.appendingPathComponent(item.path))
        }
    }

    private func compare(_ a: URL?, _ b: URL?) {
        run += 1
        isWorking = true; result = nil; at = 0
        let mine = run, spaces = ignoreSpaces
        DispatchQueue.global(qos: .userInitiated).async {
            var out: Result, equal = false
            do {
                equal = a.flatMap { a in b.map { FolderDiff.same(a, $0) } } ?? false
                let x = try a.map(Side.read), y = try b.map(Side.read)
                switch (x ?? empty(like: y!), y ?? empty(like: x!)) {
                case let (.text(l), .text(r)): out = .text(TextResult(left: l, right: r, rows: Diff.rows(l, r, ignoreSpaces: spaces)))
                case let (.picture(l), .picture(r)): out = .pictures(l, r)
                default:
                    func size(_ u: URL?) -> Int64 { Int64((try? u?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
                    out = .other(size(a), size(b))
                }
            } catch { out = .failed("Couldn't read it: \(error.localizedDescription)") }
            DispatchQueue.main.async { [self] in
                guard mine == run else { return }
                isWorking = false; result = out; same = equal
            }
        }
        @Sendable func empty(like other: Side) -> Side {
            switch other { case .text: return .text([]); case .picture: return .picture(NSImage(size: CGSize(width: 1, height: 1))); case .other: return .other(0) }
        }
    }

    /// What's shown: every row, or the changes with three lines around each. nil stands for hidden lines.
    var visible: [(id: Int, row: Diff.Row?, hidden: Int)] {
        guard case let .text(t) = result else { return [] }
        guard onlyChanges, t.rows.contains(where: { !$0.isSame }) else { return t.rows.enumerated().map { ($0, $1, 0) } }
        var keep = [Bool](repeating: false, count: t.rows.count)
        for (i, r) in t.rows.enumerated() where !r.isSame { for k in max(0, i - 3)...min(t.rows.count - 1, i + 3) { keep[k] = true } }
        var out: [(id: Int, row: Diff.Row?, hidden: Int)] = [], i = 0
        while i < keep.count {
            if keep[i] { out.append((i, t.rows[i], 0)); i += 1; continue }
            let start = i
            while i < keep.count, !keep[i] { i += 1 }
            out.append((start, nil, i - start))
        }
        return out
    }

    /// The first row of each change.
    var changes: [Int] {
        guard case let .text(t) = result else { return [] }
        return t.rows.indices.filter { !t.rows[$0].isSame && ($0 == 0 || t.rows[$0 - 1].isSame) }
    }
    func step(_ by: Int) { let n = changes.count; if n > 0 { at = (at + by + n) % n } }

    var clipboard = NSPasteboard.general
    func copyPatch() {
        guard let patch else { return }
        clipboard.clearContents()
        clipboard.setString(patch, forType: .string)
    }

    var patch: String? {
        guard case let .text(t) = result, !changes.isEmpty, let left, let right else { return nil }
        let name = file ?? right.lastPathComponent
        return Diff.patch(t.left, t.right, t.rows, left: "a/" + (file ?? left.lastPathComponent), right: "b/" + name)
    }

    var summary: String {
        if isWorking { return "Comparing…" }
        if let folder, file == nil || same && result == nil { return folder.allSatisfy { $0.state == .same } ? "The folders hold the same \(folder.count) files." : "" }
        switch result {
        case let .text(t)?:
            let gone = t.rows.filter { $0.left != nil && !$0.isSame }.count, new = t.rows.filter { $0.right != nil && !$0.isSame }.count
            if same { return "The files are identical." }
            if gone + new == 0 { return ignoreSpaces ? "Only spaces differ." : "The text is the same. Only the encoding or line endings differ." }
            return "\(gone) line\(gone == 1 ? "" : "s") on the left \(gone == 1 ? "differs" : "differ"), \(new) on the right"
        case .pictures?: return same ? "The pictures are identical." : "The pictures differ."
        case .other?: return same ? "The files are identical." : "The files differ."
        case let .failed(why)?: return why
        case nil: return ""
        }
    }
}
