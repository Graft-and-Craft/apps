import AppKit
import PDFKit

/// `DiffDrop --selftest`: compares real files and folders, and has macOS's own `patch` check the changes.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.diffdrop")
        t.equal("an edited line is one row", Diff.rows(["a", "one two three", "c"], ["a", "one 2 three", "c"]), [.same(0, 0), .changed(1, 1), .same(2, 2)])
        t.equal("a new line is only on the right", Diff.rows(["a", "c"], ["a", "b", "c"]), [.same(0, 0), .added(1), .same(1, 2)])
        t.equal("a removed line is only on the left", Diff.rows(["a", "b", "c"], ["a", "c"]), [.same(0, 0), .removed(1), .same(2, 1)])
        t.equal("nothing against nothing", Diff.rows([], []), [])
        let m = Diff.marks("price 18.00 euro", "price 19.50 euro")
        t.equal("marks only the changed words", m.left + m.right, [6..<8, 9..<11, 6..<8, 9..<11])
        t.equal("spaces can be ignored", Diff.rows(["  a b"], ["a   b "], ignoreSpaces: true), [.same(0, 0)])

        t.inTempFolder { dir in
            func put(_ path: String, _ text: String) throws -> URL {
                let url = dir.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: url, atomically: true, encoding: .utf8)
                return url
            }
            // Random edits, each checked by letting macOS's patch turn the first version into the second.
            var seed: UInt64 = 42
            func random(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
            var good = 0
            for round in 0..<40 {
                let a = (0..<(5 + random(60))).map { _ in "line \(random(25)) of text" }
                var b = a
                for _ in 0..<(1 + random(8)) {
                    switch random(3) { case 0: b.insert("new \(random(9))", at: random(b.count + 1)); case 1: if !b.isEmpty { b.remove(at: random(b.count)) }; default: if !b.isEmpty { b[random(b.count)] = "line \(random(25)) of tests" } }
                }
                let rows = Diff.rows(a, b)
                guard rows.compactMap(\.left) == Array(a.indices), rows.compactMap(\.right) == Array(b.indices) else { t.check("round \(round) loses no line", false); continue }
                if a == b { good += 1; continue }
                let file = try put("p/f.txt", a.map { $0 + "\n" }.joined()), patch = try put("p/f.patch", Diff.patch(a, b, rows, left: "a/f.txt", right: "b/f.txt"))
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/patch")
                p.arguments = ["-s", file.path, patch.path]
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
                try p.run(); p.waitUntilExit()
                if try String(contentsOf: file, encoding: .utf8) == b.map({ $0 + "\n" }).joined() { good += 1 }
            }
            t.equal("40 random edits: patch rebuilds the second file each time", good, 40)
            let long = (0..<50_000).map { "row \($0) \($0 % 7)" }
            var edited = long; edited.remove(at: 25_000); edited[100] = "row changed"
            let start = Date(), found = Diff.rows(long, edited).filter { !$0.isSame }.count
            t.check("50,000 lines in under 3 seconds", found <= 3 && Date().timeIntervalSince(start) < 3, "\(found) in \(Date().timeIntervalSince(start)) s")

            // Files, in the window.
            let model = CompareModel()
            model.clipboard = NSPasteboard(name: .init("diffdrop.selftest"))   // not the person's own
            defer { model.clipboard.releaseGlobally() }
            let window = t.open(CompareView(model: model, choose: { _ in }), size: CGSize(width: 1000, height: 600))
            @MainActor func compare(_ a: URL, _ b: URL) { model.drop([a, b]); t.wait { !model.isWorking } }
            let one = try put("one.txt", "alpha\nbeta\ngamma\n"), two = try put("two.txt", "alpha\nbeta two\ngamma\ndelta\n")
            compare(one, two)
            t.equal("counts the lines that differ", model.summary, "1 line on the left differs, 2 on the right")
            t.press("Copy Patch", in: window)
            t.check("Copy Patch copies it", model.clipboard.string(forType: .string)?.contains("+beta two") == true)
            t.press("Swap sides", in: window)
            t.wait { !model.isWorking }
            t.equal("Swap swaps", model.left, two)
            compare(one, one)
            t.equal("says when files are identical", model.summary, "The files are identical.")
            let windows = dir.appendingPathComponent("win.txt")
            try "alpha\r\nbeta\r\ngamma\r\n".data(using: .utf16)!.write(to: windows)
            compare(one, windows)
            t.equal("a Windows file with the same words", model.summary, "The text is the same. Only the encoding or line endings differ.")
            let big = try put("big1.txt", (0..<60).map { "l\($0)\n" }.joined()), big2 = try put("big2.txt", (0..<60).map { $0 == 30 ? "x\n" : "l\($0)\n" }.joined())
            compare(big, big2)
            t.check("hides unchanged lines", model.visible.contains { $0.hidden == 27 } && model.visible.count < 12, "\(model.visible.count)")
            t.press("Only changes", in: window)
            t.check("and shows them all again", model.visible.count >= 60)
            model.onlyChanges = true

            // PDF, pictures, other files.
            func pdf(_ words: String, _ name: String) -> URL {
                let url = dir.appendingPathComponent(name)
                var box = CGRect(x: 0, y: 0, width: 300, height: 200)
                let c = CGContext(url as CFURL, mediaBox: &box, nil)!
                c.beginPDFPage(nil)
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                words.draw(at: CGPoint(x: 20, y: 100), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
                NSGraphicsContext.restoreGraphicsState(); c.endPDFPage(); c.closePDF()
                return url
            }
            compare(pdf("Rent is 900 dollars", "a.pdf"), pdf("Rent is 950 dollars", "b.pdf"))
            if case let .text(r)? = model.result { t.check("PDFs are compared by their words", r.rows.contains { if case .changed = $0 { return true }; return false }, "\(r.left) \(r.right)") } else { t.check("PDFs are compared by their words", false) }
            func png(_ side: Int, _ name: String) throws -> URL {
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let url = dir.appendingPathComponent(name)
                try rep.representation(using: .png, properties: [:])!.write(to: url)
                return url
            }
            compare(try png(10, "a.png"), try png(20, "b.png"))
            t.check("pictures are shown side by side with their sizes", t.labels(in: window).contains("20 × 20"), t.labels(in: window).joined(separator: " | "))
            let bin = dir.appendingPathComponent("x.bin"), bin2 = dir.appendingPathComponent("y.bin")
            try Data([0, 1, 2]).write(to: bin); try Data([0, 1, 3]).write(to: bin2)
            compare(bin, bin2)
            t.equal("other files: says whether they differ", model.summary, "The files differ.")

            // Folders.
            for (p, x) in [("L/same.txt", "s"), ("L/sub/edit.txt", "old"), ("L/gone.txt", "g"), ("L/node_modules/x.js", "1"), ("R/same.txt", "s"), ("R/sub/edit.txt", "new"), ("R/new.txt", "n")] { _ = try put(p, x) }
            compare(dir.appendingPathComponent("L"), dir.appendingPathComponent("R"))
            t.wait { model.folder != nil && !model.isWorking }
            t.equal("folders: every file has its state", (model.folder ?? []).map { "\($0.path) \($0.state.rawValue)" }, ["gone.txt Only left", "new.txt Only right", "sub/edit.txt Changed", "same.txt Same"])
            t.press("sub/edit.txt, Changed", in: window)
            t.wait { !model.isWorking }
            t.equal("choosing a file shows its changes", model.changes.count, 1)
            compare(dir.appendingPathComponent("L"), one)
            t.check("a folder and a file can't be compared", model.summary.hasPrefix("One is a folder"))
            window.close()
        }
        return t.finish()
    }
}
