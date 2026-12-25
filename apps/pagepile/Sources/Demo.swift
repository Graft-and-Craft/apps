import AppKit
import PDFKit

/// Made-up pages for the screenshot: drawn receipts, a photo and a two-page letter.
@MainActor
enum Demo {
    static let tint = (NSColor(srgbRed: 0.99, green: 0.80, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.95, green: 0.55, blue: 0.50, alpha: 1))

    static func fill(_ pile: Pile) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pagepile-demo-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (name, title, lines) in [("Train receipt", "Rail Tickets", ["Seattle to Portland", "Seat 14A", "Total  $42.00"]),
                                     ("Hotel receipt", "Harbor Inn", ["2 nights", "City tax", "Total  $318.40"])] {
            let url = dir.appendingPathComponent("\(name).png")
            if let i = paper(CGSize(width: 520, height: 700), title, lines) { _ = Picture.write(i, to: url); urls.append(url) }
        }
        let photo = dir.appendingPathComponent("Whiteboard.jpg")
        if let i = hills() { _ = Picture.write(i, to: photo); urls.append(photo) }
        let letter = PDFDocument()
        for (n, lines) in [["Dear Sam,", "Here are the receipts from", "the Portland trip."], ["Lunch  $18.20", "Taxi  $24.00", "Thank you!"]].enumerated() {
            guard let i = paper(CGSize(width: 612, height: 792), n == 0 ? "Expenses, March" : "Other costs", lines),
                  let data = Picture.pdfPage(i, paper: .letter), let page = PDFDocument(data: data)?.page(at: 0) else { continue }
            letter.insert(page, at: n)
        }
        let pdf = dir.appendingPathComponent("Letter.pdf")
        letter.write(to: pdf)
        pile.add([pdf] + urls)
        pile.selected = pile.pages.first?.id
        try? FileManager.default.removeItem(at: dir)
    }

    private static func draw(_ size: CGSize, _ body: () -> Void) -> CGImage? {
        guard let c = Picture.context(Int(size.width), Int(size.height)) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }

    static func paper(_ size: CGSize, _ title: String, _ lines: [String]) -> CGImage? {
        draw(size) {
            NSColor(white: 0.995, alpha: 1).setFill()
            CGRect(origin: .zero, size: size).fill()
            (title as NSString).draw(at: CGPoint(x: 50, y: size.height - 120), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 46), .foregroundColor: NSColor.black])
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 50, y: size.height - 210 - CGFloat(i) * 60), withAttributes: [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.darkGray])
            }
        }
    }

    static func hills() -> CGImage? {
        let size = CGSize(width: 1000, height: 700)
        return draw(size) {
            NSGradient(colors: [NSColor(srgbRed: 0.99, green: 0.80, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.45, green: 0.42, blue: 0.70, alpha: 1)])!.draw(in: CGRect(origin: .zero, size: size), angle: 90)
            NSColor(srgbRed: 1, green: 0.94, blue: 0.78, alpha: 1).setFill()
            NSBezierPath(ovalIn: CGRect(x: 640, y: 330, width: 150, height: 150)).fill()
            for (i, shade) in [0.42, 0.30, 0.19].enumerated() {
                let y = CGFloat(300 - i * 90), hill = NSBezierPath()
                hill.move(to: .zero)
                hill.line(to: CGPoint(x: 0, y: y))
                hill.curve(to: CGPoint(x: 1000, y: y - 30), controlPoint1: CGPoint(x: 300, y: y + 150), controlPoint2: CGPoint(x: 650, y: y - 130))
                hill.line(to: CGPoint(x: 1000, y: 0))
                hill.close()
                NSColor(srgbRed: shade * 0.7, green: shade, blue: shade * 1.2, alpha: 1).setFill()
                hill.fill()
            }
        }
    }
}
