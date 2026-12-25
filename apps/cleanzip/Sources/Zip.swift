import Compression
import Foundation

/// The files macOS adds for itself, which other systems show as clutter.
enum MacJunk {
    static func isJunk(_ name: String) -> Bool {
        name == ".DS_Store" || name == "__MACOSX" || name.hasPrefix("._") || name == ".localized" || name == "Icon\r"
            || [".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100", ".apdisk"].contains(name)
    }
    /// A path inside a zip.
    static func isJunk(path: String) -> Bool { path.split(separator: "/").contains { isJunk(String($0)) } }
}

enum ZipError: LocalizedError {
    case notAZip, damaged, cantRead(String), changed(String)
    var errorDescription: String? {
        switch self {
        case .notAZip: return "This isn't a zip file."
        case .damaged: return "This zip is damaged."
        case let .cantRead(name): return "Couldn't read \(name)."
        case let .changed(name): return "\(name) changed while it was being zipped. Try again."
        }
    }
}

private extension Data {
    mutating func add<T: FixedWidthInteger>(_ v: T) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
    func number<T: FixedWidthInteger>(_ at: Int, as: T.Type) -> T {
        withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self)) }
    }
    mutating func put<T: FixedWidthInteger>(_ v: T, at: Int) { Swift.withUnsafeBytes(of: v.littleEndian) { replaceSubrange(startIndex + at..<startIndex + at + MemoryLayout<T>.size, with: $0) } }
}

struct CRC32 {
    private static let tables: [[UInt32]] = {
        var t = [[UInt32]](repeating: [UInt32](repeating: 0, count: 256), count: 8)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
            t[0][i] = c
        }
        for i in 0..<256 { for k in 1..<8 { t[k][i] = (t[k - 1][i] >> 8) ^ t[0][Int(t[k - 1][i] & 0xFF)] } }
        return t
    }()
    private static let flat: [UInt32] = tables.flatMap { $0 }
    private var state: UInt32 = 0xFFFF_FFFF
    var value: UInt32 { ~state }

    mutating func add(_ data: Data) {
        var c = state
        Self.flat.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { p in
                var i = 0
                while i + 8 <= p.count {
                    let a = UInt32(littleEndian: p.loadUnaligned(fromByteOffset: i, as: UInt32.self)) ^ c, b = UInt32(littleEndian: p.loadUnaligned(fromByteOffset: i + 4, as: UInt32.self))
                    c = t[1792 + Int(a & 255)] ^ t[1536 + Int(a >> 8 & 255)] ^ t[1280 + Int(a >> 16 & 255)] ^ t[1024 + Int(a >> 24)]
                        ^ t[768 + Int(b & 255)] ^ t[512 + Int(b >> 8 & 255)] ^ t[256 + Int(b >> 16 & 255)] ^ t[Int(b >> 24)]
                    i += 8
                }
                while i < p.count { c = t[Int((c ^ UInt32(p[i])) & 255)] ^ (c >> 8); i += 1 }
            }
        }
        state = c
    }
}

/// Writes zips that open the same on Windows, Linux and the Mac: names marked as UTF-8 in the form Windows
/// uses, no Mac-only files, and Zip64 for anything over 4 GB.
final class ZipWriter {
    private let out: FileHandle
    private var offset: UInt64 = 0
    private var central = Data()
    private var count: UInt64 = 0

    init(_ url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        out = try FileHandle(forWritingTo: url)
    }

    private func write(_ d: Data) throws { try out.write(contentsOf: d); offset += UInt64(d.count) }

    private static func dosTime(_ date: Date) -> (time: UInt16, day: UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        guard let y = c.year, y >= 1980, y < 2108 else { return (0, 0x21) }
        return (UInt16(c.hour! << 11 | c.minute! << 5 | c.second! / 2), UInt16((y - 1980) << 9 | c.month! << 5 | c.day!))
    }

    /// `path` uses / between folders; a folder's ends with one.
    func add(path: String, file: URL?, link: String? = nil, mode: UInt16, date: Date, progress: (Int64) throws -> Void = { _ in }) throws {
        let name = Data(path.precomposedStringWithCanonicalMapping.utf8), when = Self.dosTime(date), start = offset
        let isFolder = path.hasSuffix("/")
        // Sizes aren't known yet, so leave room for them, 64-bit, and fill them in afterwards.
        func local(_ method: UInt16, _ crc: UInt32, _ packed: UInt64, _ full: UInt64, big: Bool) -> Data {
            var h = Data()
            h.add(UInt32(0x0403_4B50)); h.add(UInt16(big ? 45 : 20)); h.add(UInt16(0x0800)); h.add(method); h.add(when.time); h.add(when.day); h.add(crc)
            h.add(big ? UInt32.max : UInt32(packed)); h.add(big ? UInt32.max : UInt32(full)); h.add(UInt16(name.count)); h.add(UInt16(big ? 20 : 0))
            h.append(name)
            if big { h.add(UInt16(1)); h.add(UInt16(16)); h.add(full); h.add(packed) }
            return h
        }
        var crc = CRC32(), full: UInt64 = 0, packed: UInt64 = 0, method: UInt16 = 0
        let size = try file.map { UInt64(try FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int64 ?? 0) } ?? 0
        let big = size >= 0xF000_0000
        if let link {
            let d = Data(link.utf8)
            crc.add(d); full = UInt64(d.count); packed = full
            try write(local(0, crc.value, packed, full, big: false)); try write(d)
        } else if let file, size > 0 {
            method = 8
            try write(local(method, 0, 0, 0, big: big))
            let input: FileHandle
            do { input = try FileHandle(forReadingFrom: file) } catch { throw ZipError.cantRead(file.lastPathComponent) }
            defer { try? input.close() }
            var failed: Error?
            // Apple's "zlib" is the bare deflate stream that zips hold.
            let filter = try OutputFilter(.compress, using: .zlib) { [self] d in
                guard let d, failed == nil else { return }
                do { try write(d); packed += UInt64(d.count) } catch { failed = error }
            }
            while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
                crc.add(chunk); full += UInt64(chunk.count)
                try filter.write(chunk)
                if let failed { throw failed }
                try progress(Int64(chunk.count))
            }
            try filter.finalize()
            if let failed { throw failed }
            guard full == size else { throw ZipError.changed(file.lastPathComponent) }
            try out.seek(toOffset: start)
            try out.write(contentsOf: local(method, crc.value, packed, full, big: big))
            try out.seek(toOffset: offset)
        } else {
            try write(local(0, 0, 0, 0, big: false))
        }
        var extra = Data()
        let bigOffset = start >= 0xFFFF_FFFF
        if big { extra.add(full); extra.add(packed) }
        if bigOffset { extra.add(start) }
        var c = Data()
        c.add(UInt32(0x0201_4B50)); c.add(UInt16(3 << 8 | (extra.isEmpty ? 20 : 45))); c.add(UInt16(extra.isEmpty ? 20 : 45)); c.add(UInt16(0x0800)); c.add(method); c.add(when.time); c.add(when.day); c.add(crc.value)
        c.add(big ? UInt32.max : UInt32(packed)); c.add(big ? UInt32.max : UInt32(full)); c.add(UInt16(name.count)); c.add(UInt16(extra.isEmpty ? 0 : extra.count + 4))
        c.add(UInt16(0)); c.add(UInt16(0)); c.add(UInt16(0))
        let kind: UInt32 = link != nil ? 0o120000 : isFolder ? 0o040000 : 0o100000
        c.add((kind | UInt32(mode)) << 16 | (isFolder ? 0x10 : 0)); c.add(bigOffset ? UInt32.max : UInt32(start))
        c.append(name)
        if !extra.isEmpty { c.add(UInt16(1)); c.add(UInt16(extra.count)); c.append(extra) }
        central.append(c)
        count += 1
    }

    func finish() throws {
        let start = offset
        try write(central)
        try write(Self.ending(count: count, size: UInt64(central.count), start: start))
        try out.close()
    }

    static func ending(count: UInt64, size: UInt64, start: UInt64) -> Data {
        var e = Data()
        if count >= 0xFFFF || start >= 0xFFFF_FFFF || size >= 0xFFFF_FFFF {
            e.add(UInt32(0x0606_4B50)); e.add(UInt64(44)); e.add(UInt16(3 << 8 | 45)); e.add(UInt16(45)); e.add(UInt32(0)); e.add(UInt32(0)); e.add(count); e.add(count); e.add(size); e.add(start)
            e.add(UInt32(0x0706_4B50)); e.add(UInt32(0)); e.add(start + size); e.add(UInt32(1))
        }
        e.add(UInt32(0x0605_4B50)); e.add(UInt16(0)); e.add(UInt16(0)); e.add(UInt16(min(count, 0xFFFF))); e.add(UInt16(min(count, 0xFFFF)))
        e.add(UInt32(min(size, 0xFFFF_FFFF))); e.add(UInt32(min(start, 0xFFFF_FFFF))); e.add(UInt16(0))
        return e
    }
}

/// Reads an existing zip's list, and copies it without the Mac-only files. Packed data is copied as it is,
/// so nothing is unpacked and passwords keep working.
struct ZipReader {
    struct Entry {
        let name: String
        let start: UInt64
        fileprivate let record: Data
        fileprivate let bigOffsetAt: Int?
    }
    let url: URL
    let entries: [Entry]
    private let listStart: UInt64

    init(_ url: URL) throws {
        self.url = url
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let length = try file.seekToEnd()
        func read(_ at: UInt64, _ n: Int) throws -> Data {
            try file.seek(toOffset: at)
            guard let d = try file.read(upToCount: n), d.count == n else { throw ZipError.damaged }
            return Data(d)
        }
        // The list's address is at the end, before an optional comment.
        guard length >= 22 else { throw ZipError.notAZip }
        let tailStart = length - min(length, 65_557), tail = try read(tailStart, Int(length - tailStart))
        guard let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: { tail.number($0, as: UInt32.self) == 0x0605_4B50 }) else { throw ZipError.notAZip }
        var count = UInt64(tail.number(end + 10, as: UInt16.self)), size = UInt64(tail.number(end + 12, as: UInt32.self)), start = UInt64(tail.number(end + 16, as: UInt32.self))
        if end >= 20, tail.number(end - 20, as: UInt32.self) == 0x0706_4B50 {
            let big = try read(tail.number(end - 12, as: UInt64.self), 56)
            guard big.number(0, as: UInt32.self) == 0x0606_4B50 else { throw ZipError.damaged }
            count = big.number(32, as: UInt64.self); size = big.number(40, as: UInt64.self); start = big.number(48, as: UInt64.self)
        }
        guard start <= length, size <= length - start else { throw ZipError.damaged }
        listStart = start
        let list = try read(start, Int(size))
        var found: [Entry] = [], i = 0
        while i + 46 <= list.count, list.number(i, as: UInt32.self) == 0x0201_4B50 {
            let n = Int(list.number(i + 28, as: UInt16.self)), x = Int(list.number(i + 30, as: UInt16.self)), k = Int(list.number(i + 32, as: UInt16.self))
            guard i + 46 + n + x + k <= list.count else { throw ZipError.damaged }
            let record = Data(list[i..<i + 46 + n + x + k])
            var at = UInt64(record.number(42, as: UInt32.self)), bigAt: Int?
            if at == 0xFFFF_FFFF {
                var e = 46 + n
                while e + 4 <= 46 + n + x {
                    let id = record.number(e, as: UInt16.self), len = Int(record.number(e + 2, as: UInt16.self))
                    if id == 1 {
                        let spot = e + 4 + (record.number(24, as: UInt32.self) == .max ? 8 : 0) + (record.number(20, as: UInt32.self) == .max ? 8 : 0)
                        guard spot + 8 <= record.count else { throw ZipError.damaged }
                        at = record.number(spot, as: UInt64.self); bigAt = spot
                    }
                    e += 4 + len
                }
            }
            guard at < start else { throw ZipError.damaged }
            let raw = record[46..<46 + n]
            found.append(Entry(name: String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? "", start: at, record: record, bigOffsetAt: bigAt))
            i += 46 + n + x + k
        }
        guard UInt64(found.count) == count else { throw ZipError.damaged }
        entries = found
    }

    var junk: [Entry] { entries.filter { MacJunk.isJunk(path: $0.name) } }

    func clean(to target: URL, progress: (Double) throws -> Void = { _ in }) throws {
        FileManager.default.createFile(atPath: target.path, contents: nil)
        let input = try FileHandle(forReadingFrom: url), out = try FileHandle(forWritingTo: target)
        defer { try? input.close(); try? out.close() }
        // Each entry runs to where the next one starts.
        let starts = entries.map(\.start).sorted() + [listStart]
        let ends = Dictionary(zip(starts, starts.dropFirst()), uniquingKeysWith: { max($0, $1) })
        var offset: UInt64 = 0, list = Data(), kept: UInt64 = 0
        for entry in entries.sorted(by: { $0.start < $1.start }) where !MacJunk.isJunk(path: entry.name) {
            guard let end = ends[entry.start] else { throw ZipError.damaged }
            var record = entry.record
            if let spot = entry.bigOffsetAt { record.put(offset, at: spot) } else { record.put(UInt32(offset), at: 42) }
            list.append(record)
            kept += 1
            try input.seek(toOffset: entry.start)
            var left = end - entry.start
            while left > 0 {
                guard let d = try input.read(upToCount: Int(min(left, 1 << 20))), !d.isEmpty else { throw ZipError.damaged }
                try out.write(contentsOf: d)
                left -= UInt64(d.count); offset += UInt64(d.count)
                try progress(Double(offset) / Double(max(1, listStart)))
            }
        }
        try out.write(contentsOf: list)
        try out.write(contentsOf: ZipWriter.ending(count: kept, size: UInt64(list.count), start: offset))
    }
}
