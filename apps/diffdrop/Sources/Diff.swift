import Foundation

/// Finds what changed between two lists of lines.
enum Diff {
    enum Row: Equatable {
        /// Line numbers from 0 on each side.
        case same(Int, Int), removed(Int), added(Int)
        /// A line that was edited: shown on one row, with the changed words marked.
        case changed(Int, Int)
        var isSame: Bool { if case .same = self { return true }; return false }
        var left: Int? { switch self { case let .same(l, _), let .changed(l, _), let .removed(l): return l; case .added: return nil } }
        var right: Int? { switch self { case let .same(_, r), let .changed(_, r), let .added(r): return r; case .removed: return nil } }
    }

    static func rows(_ a: [String], _ b: [String], ignoreSpaces: Bool = false) -> [Row] {
        // Numbers compare faster than text.
        var ids: [String: Int] = [:]
        func number(_ s: String) -> Int {
            let key = ignoreSpaces ? s.split(whereSeparator: \.isWhitespace).joined(separator: " ") : s
            if let n = ids[key] { return n }
            ids[key] = ids.count
            return ids.count - 1
        }
        let pairs = matches(a.map(number), b.map(number))
        var rows: [Row] = [], i = 0, j = 0
        func gap(to x: Int, _ y: Int) {
            let left = Array(i..<x), right = Array(j..<y)
            // The same number of lines gone and new is usually an edit, line by line; otherwise pair those that look alike.
            var r = 0
            for l in left {
                if left.count == right.count, alike(a[l], b[right[r]]) { rows.append(.changed(l, right[r])); r += 1; continue }
                if left.count != right.count, left.count * right.count < 40_000, let hit = (r..<right.count).first(where: { alike(a[l], b[right[$0]]) }) {
                    while r < hit { rows.append(.added(right[r])); r += 1 }
                    rows.append(.changed(l, right[r])); r += 1
                } else {
                    rows.append(.removed(l))
                    if left.count == right.count { rows.append(.added(right[r])); r += 1 }
                }
            }
            while r < right.count { rows.append(.added(right[r])); r += 1 }
            i = x; j = y
        }
        for (x, y) in pairs { gap(to: x, y); rows.append(.same(x, y)); i = x + 1; j = y + 1 }
        gap(to: a.count, b.count)
        return rows
    }

    /// Lines that share at least half their words.
    private static func alike(_ a: String, _ b: String) -> Bool {
        let x = words(a).filter { !$0.allSatisfy(\.isWhitespace) }, y = words(b).filter { !$0.allSatisfy(\.isWhitespace) }
        guard !x.isEmpty, !y.isEmpty, x.count < 2_000, y.count < 2_000 else { return false }
        var counts: [Substring: Int] = [:]
        x.forEach { counts[$0, default: 0] += 1 }
        let shared = y.reduce(0) { n, w in if let c = counts[w], c > 0 { counts[w] = c - 1; return n + 1 }; return n }
        return Double(shared) * 2 / Double(x.count + y.count) >= 0.5
    }

    static func words(_ s: String) -> [Substring] {
        var out: [Substring] = [], start = s.startIndex, i = s.startIndex
        func kind(_ c: Character) -> Int { c.isLetter || c.isNumber || c == "_" ? 0 : c.isWhitespace ? 1 : 2 }
        while i < s.endIndex {
            let next = s.index(after: i)
            // Letters and spaces run together; every sign is its own piece.
            if next == s.endIndex || kind(s[i]) == 2 || kind(s[next]) != kind(s[i]) { out.append(s[start..<next]); start = next }
            i = next
        }
        return out
    }

    /// Which parts of two edited lines differ, as character offsets.
    static func marks(_ a: String, _ b: String) -> (left: [Range<Int>], right: [Range<Int>]) {
        let x = words(a), y = words(b)
        var ids: [Substring: Int] = [:]
        func number(_ s: Substring) -> Int { if let n = ids[s] { return n }; ids[s] = ids.count; return ids.count - 1 }
        let pairs = matches(x.map(number), y.map(number))
        func ranges(_ w: [Substring], _ kept: Set<Int>) -> [Range<Int>] {
            var out: [Range<Int>] = [], at = 0
            for (i, word) in w.enumerated() {
                let end = at + word.count
                if !kept.contains(i) { if let last = out.last, last.upperBound == at { out[out.count - 1] = last.lowerBound..<end } else { out.append(at..<end) } }
                at = end
            }
            return out
        }
        return (ranges(x, Set(pairs.map(\.0))), ranges(y, Set(pairs.map(\.1))))
    }

    /// The longest useful run of matches. Lines that appear once on both sides are matched first (as git's
    /// "patience" does, which keeps functions whole), then the gaps between them are compared exactly.
    static func matches(_ a: [Int], _ b: [Int]) -> [(Int, Int)] {
        var out: [(Int, Int)] = []
        func go(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) {
            var a0 = a0, a1 = a1, b0 = b0, b1 = b1
            while a0 < a1, b0 < b1, a[a0] == b[b0] { out.append((a0, b0)); a0 += 1; b0 += 1 }
            var tail: [(Int, Int)] = []
            while a0 < a1, b0 < b1, a[a1 - 1] == b[b1 - 1] { a1 -= 1; b1 -= 1; tail.append((a1, b1)) }
            defer { out.append(contentsOf: tail.reversed()) }
            guard a0 < a1, b0 < b1 else { return }
            let anchors = unique(a0, a1, b0, b1)
            if anchors.isEmpty { return exact(a0, a1, b0, b1) }
            var x = a0, y = b0
            for (i, j) in anchors { go(x, i, y, j); out.append((i, j)); x = i + 1; y = j + 1 }
            go(x, a1, y, b1)
        }
        func unique(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) -> [(Int, Int)] {
            var inA: [Int: Int] = [:], inB: [Int: Int] = [:]
            for i in a0..<a1 { inA[a[i]] = inA[a[i]] == nil ? i : -1 }
            for j in b0..<b1 { inB[b[j]] = inB[b[j]] == nil ? j : -1 }
            let pairs = inA.compactMap { key, i -> (Int, Int)? in i >= 0 ? inB[key].flatMap { $0 >= 0 ? (i, $0) : nil } : nil }.sorted { $0.0 < $1.0 }
            // The longest run that rises on both sides.
            var piles: [Int] = [], back = [Int](repeating: -1, count: pairs.count)
            for (k, p) in pairs.enumerated() {
                var lo = 0, hi = piles.count
                while lo < hi { let mid = (lo + hi) / 2; if pairs[piles[mid]].1 < p.1 { lo = mid + 1 } else { hi = mid } }
                if lo > 0 { back[k] = piles[lo - 1] }
                if lo == piles.count { piles.append(k) } else { piles[lo] = k }
            }
            var run: [(Int, Int)] = [], k = piles.last ?? -1
            while k >= 0 { run.append(pairs[k]); k = back[k] }
            return run.reversed()
        }
        /// Exact, by table. A gap too large for that, with no line to hold on to, counts as replaced.
        func exact(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) {
            let n = a1 - a0, m = b1 - b0
            guard n * m <= 16_000_000 else { return }
            var t = [Int32](repeating: 0, count: (n + 1) * (m + 1))
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    t[i * (m + 1) + j] = a[a0 + i] == b[b0 + j] ? t[(i + 1) * (m + 1) + j + 1] + 1 : max(t[(i + 1) * (m + 1) + j], t[i * (m + 1) + j + 1])
                }
            }
            var i = 0, j = 0
            while i < n, j < m {
                if a[a0 + i] == b[b0 + j] { out.append((a0 + i, b0 + j)); i += 1; j += 1 }
                else if t[(i + 1) * (m + 1) + j] >= t[i * (m + 1) + j + 1] { i += 1 } else { j += 1 }
            }
        }
        go(0, a.count, 0, b.count)
        return out
    }

    /// The change in the form that `patch` and `git apply` read.
    static func patch(_ a: [String], _ b: [String], _ rows: [Row], left: String, right: String, context: Int = 3) -> String {
        var out = "--- \(left)\n+++ \(right)\n", k = 0
        while let first = rows[k...].firstIndex(where: { !$0.isSame }) {
            var last = first, i = first
            while i < rows.count, i - last <= context * 2 { if !rows[i].isSame { last = i }; i += 1 }
            let start = max(k, first - context), end = min(rows.count, last + context + 1), part = rows[start..<end]
            let before = rows[..<start]
            let l = part.compactMap(\.left).count, r = part.compactMap(\.right).count
            let l0 = before.reduce(0) { $0 + ($1.left == nil ? 0 : 1) }, r0 = before.reduce(0) { $0 + ($1.right == nil ? 0 : 1) }
            out += "@@ -\(l == 0 ? l0 : l0 + 1),\(l) +\(r == 0 ? r0 : r0 + 1),\(r) @@\n"
            var gone: [String] = [], new: [String] = []
            func flush() { out += (gone.map { "-\($0)\n" } + new.map { "+\($0)\n" }).joined(); gone = []; new = [] }
            for row in part {
                if case let .same(_, y) = row { flush(); out += " \(b[y])\n"; continue }
                if let x = row.left { gone.append(a[x]) }
                if let y = row.right { new.append(b[y]) }
            }
            flush()
            k = end
            if k >= rows.count { break }
        }
        return out
    }
}
