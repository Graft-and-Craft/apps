import AppKit
import PDFKit

/// `PagePile --selftest`: joins real files in a temp folder and reads the results back.
@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let t = Checks()
        t.shell(bundleID: "app.graftandcraft.pagepile")
        t.inTempFolder { dir in
            @MainActor func flat(_ name: String, _ w: Int, _ h: Int, _ color: NSColor, orientation: Int = 1) -> URL {
                let url = dir.appendingPathComponent(name), c = Picture.context(w, h)!
                c.setFillColor(color.cgColor)
                c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                let type = name.hasSuffix("png") ? "public.png" : name.hasSuffix("heic") ? "public.heic" : "public.jpeg"
                let to = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil)!
                CGImageDestinationAddImage(to, c.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
                t.check("wrote \(name)", CGImageDestinationFinalize(to))
                return url
            }
            func color(_ image: CGImage?, _ x: Int, _ y: Int) -> String {
                guard let image, let p = NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return "none" }
                return p.redComponent > 0.7 ? "red" : p.blueComponent > 0.7 ? "blue" : p.greenComponent > 0.5 ? "green" : "other"
            }
            let red = flat("1 red.png", 300, 200, .red), blue = flat("2 blue.jpg", 600, 600, .blue)
            let phone = flat("10 phone.heic", 400, 300, .green, orientation: 6)   // a phone held upright

            // A PDF with real text, two pages.
            let text = PDFDocument()
            for n in 1...2 {
                let view = NSTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
                view.string = "Hello page \(n)"
                text.insert(PDFDocument(data: view.dataWithPDF(inside: view.bounds))!.page(at: 0)!, at: n - 1)
            }
            let pdf = dir.appendingPathComponent("letter.pdf")
            text.write(to: pdf)

            let pile = Pile()
            pile.add([red, blue, phone, pdf])
            t.equal("three pictures and a two-page PDF make five pages", pile.pages.count, 5)
            t.equal("a PDF's pages are named", pile.pages.last?.name ?? "", "letter.pdf, page 2")

            let out = dir.appendingPathComponent("out.pdf")
            t.check("saves the PDF", pile.pdf().write(to: out))
            let read = PDFDocument(url: out)
            t.equal("the PDF has every page", read?.pageCount ?? 0, 5)
            t.check("text in a PDF stays text", read?.page(at: 3)?.string?.contains("Hello page 1") == true)
            func shape(_ i: Int) -> CGSize { read?.page(at: i)?.bounds(for: .mediaBox).size ?? .zero }
            t.check("a page takes its picture's shape", abs(shape(0).width / shape(0).height - 1.5) < 0.02, "\(shape(0))")
            t.check("a phone photo is upright", shape(2).height > shape(2).width, "\(shape(2))")

            pile.paper = .a4
            let a4 = pile.pdf()
            t.equal("A4 is A4", a4.page(at: 1)?.bounds(for: .mediaBox).size ?? .zero, CGSize(width: 595, height: 842))
            t.check("a wide picture gets wide paper", (a4.page(at: 0)?.bounds(for: .mediaBox).width ?? 0) == 842)
            pile.paper = .picture

            // Order, turning, removing.
            let ids = pile.pages.map(\.id)
            pile.move(ids[0], by: 1)
            t.equal("moves later", pile.pages.map(\.id), [ids[1], ids[0], ids[2], ids[3], ids[4]])
            pile.move(ids[1], by: -1)
            t.equal("the first can't move earlier", pile.pages.first?.id, ids[1])
            pile.move(ids[4], to: ids[1])
            t.equal("dragging the last onto the first makes it first", pile.pages.map(\.id), [ids[4], ids[1], ids[0], ids[2], ids[3]])
            pile.turn(ids[0])
            let turned = pile.pdf().page(at: 2)?.bounds(for: .mediaBox).size ?? .zero
            t.check("a turned picture is turned in the PDF", turned.height > turned.width, "\(turned)")
            pile.turn(ids[4])
            t.equal("a turned PDF page is turned", pile.pdf().page(at: 0)?.rotation ?? -1, 90)
            pile.remove(ids[4])
            t.equal("removes one page", pile.pages.count, 4)

            // One picture.
            pile.clear()
            pile.add([red, blue])
            let down = pile.picture(.down)
            t.equal("stacked: as wide as the widest, heights added", [down?.width ?? 0, down?.height ?? 0], [600, 1000])
            t.equal("the first picture is on top", color(down, 300, 100), "red")
            t.equal("the second is under it", color(down, 300, 800), "blue")
            let across = pile.picture(.across)
            t.equal("side by side: as tall as the tallest", [across?.width ?? 0, across?.height ?? 0], [1500, 600])
            t.equal("the first picture is on the left", color(across, 100, 300), "red")
            let jpg = dir.appendingPathComponent("joined.jpg")
            t.check("saves the picture", down.map { Picture.write($0, to: jpg) } == true && Picture.load(jpg, maxPixels: nil)?.height == 1000)

            // Smaller file, from a detailed picture.
            let noise = Picture.context(3000, 2000)!
            for x in stride(from: 0, to: 3000, by: 20) { for y in stride(from: 0, to: 2000, by: 20) {
                noise.setFillColor(CGColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1))
                noise.fill(CGRect(x: x, y: y, width: 20, height: 20)) } }
            let big = dir.appendingPathComponent("big.jpg")
            _ = Picture.write(noise.makeImage()!, to: big)
            pile.clear()
            pile.add([big])
            let full = pile.pdf().dataRepresentation()?.count ?? 0
            let original = (try? Data(contentsOf: big).count) ?? 0
            t.check("a JPEG isn't compressed again", abs(full - original) < original / 10, "\(original) in, \(full) out")
            pile.smaller = true
            let small = pile.pdf().dataRepresentation()?.count ?? 0
            t.check("Smaller file is under half the size", small > 0 && small * 2 < full, "\(full) to \(small)")

            // What can't be used is said, and a folder works.
            pile.clear()
            let note = dir.appendingPathComponent("note.txt")
            try "hi".write(to: note, atomically: true, encoding: .utf8)
            let locked = dir.appendingPathComponent("locked.pdf")
            text.write(to: locked, withOptions: [.userPasswordOption: "x", .ownerPasswordOption: "y"])
            pile.add([note, locked, red])
            t.equal("keeps what it can read", pile.pages.count, 1)
            t.check("says what was left out", pile.message?.contains("note.txt isn't a picture or a PDF") == true && pile.message?.contains("locked.pdf needs a password") == true, pile.message ?? "")
            let folder = dir.appendingPathComponent("scans")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for u in [red, blue, phone] { try FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(u.lastPathComponent)) }
            pile.clear()
            pile.add([folder])
            let window = t.open(PileView(pile: pile, actions: PileActions(pile: pile)), size: CGSize(width: 860, height: 500))
            t.press("Move 1 red.png later", in: window)
            t.equal("the arrow button moves the page", pile.pages.map(\.name), ["2 blue.jpg", "1 red.png", "10 phone.heic"])
            t.press("Turn 1 red.png", in: window)
            t.equal("the turn button turns it", pile.pages[1].turns, 1)
            t.press("Remove 2 blue.jpg", in: window)
            t.equal("the bin removes it", pile.pages.map(\.name), ["1 red.png", "10 phone.heic"])
            t.press("Smaller file", in: window)
            t.check("the checkbox turns Smaller file off", !pile.smaller)
            t.press("Clear", in: window)
            t.check("Clear empties the pile", pile.pages.isEmpty)
            t.check("an empty pile says what to drop", t.labels(in: window).contains("Drop pictures and PDFs here"), "\(t.labels(in: window))")
            window.close()

            pile.add([folder])
            t.equal("a folder's files come in Finder's order", pile.pages.map(\.name), ["1 red.png", "2 blue.jpg", "10 phone.heic"])
        }
        return t.finish()
    }
}
