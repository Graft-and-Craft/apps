import AppKit
import PDFKit
import UniformTypeIdentifiers

/// One page of the pile: a picture, or one page of a PDF.
struct PilePage: Identifiable {
    enum Content {
        case picture(URL)
        case pdf(PDFDocument, index: Int)
    }
    let id = UUID()
    let content: Content
    let name: String
    let thumbnail: NSImage
    /// Quarter turns to the right.
    var turns = 0
}

enum Paper: String, CaseIterable, Identifiable {
    case picture = "Same as each picture", letter = "US Letter", a4 = "A4"
    var id: String { rawValue }
    /// Portrait size in points.
    var size: CGSize? {
        switch self {
        case .picture: return nil
        case .letter: return CGSize(width: 612, height: 792)
        case .a4: return CGSize(width: 595, height: 842)
        }
    }
}

/// Everything PagePile does, without its window.
@MainActor
final class Pile: ObservableObject {
    @Published private(set) var pages: [PilePage] = []
    @Published var selected: UUID?
    @Published var paper: Paper = .picture
    @Published var smaller = false
    @Published var message: String?

    // MARK: Adding

    /// Adds pictures, PDFs and what's inside folders, in name order. What can't be read is named in `message`.
    func add(_ urls: [URL]) {
        var skipped: [String] = []
        for url in urls.flatMap(Self.expand) {
            let type = UTType(filenameExtension: url.pathExtension.lowercased())
            if type?.conforms(to: .pdf) == true {
                guard let doc = PDFDocument(url: url) else { skipped.append("\(url.lastPathComponent) can't be opened"); continue }
                guard !doc.isLocked else { skipped.append("\(url.lastPathComponent) needs a password"); continue }
                for i in 0..<doc.pageCount {
                    guard let page = doc.page(at: i) else { continue }
                    let name = doc.pageCount == 1 ? url.lastPathComponent : "\(url.lastPathComponent), page \(i + 1)"
                    pages.append(PilePage(content: .pdf(doc, index: i), name: name, thumbnail: page.thumbnail(of: CGSize(width: 320, height: 320), for: .mediaBox)))
                }
            } else if let image = Picture.load(url, maxPixels: 320) {
                pages.append(PilePage(content: .picture(url), name: url.lastPathComponent, thumbnail: NSImage(cgImage: image, size: .zero)))
            } else {
                skipped.append("\(url.lastPathComponent) isn't a picture or a PDF")
            }
        }
        message = skipped.isEmpty ? nil : "Left out: " + skipped.joined(separator: "; ") + "."
    }

    /// A folder becomes the files in it, in the order Finder shows them ("2" before "10").
    private static func expand(_ url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [url] }
        let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
        return inside.filter { !$0.hasDirectoryPath }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    // MARK: Arranging

    func move(_ id: UUID, by step: Int) {
        guard let from = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(from + step) else { return }
        pages.insert(pages.remove(at: from), at: from + step)
    }

    /// Dragging `id` onto `target` puts it in the target's place.
    func move(_ id: UUID, to target: UUID) {
        guard id != target, let from = pages.firstIndex(where: { $0.id == id }), let to = pages.firstIndex(where: { $0.id == target }) else { return }
        pages.insert(pages.remove(at: from), at: to)
    }

    func turn(_ id: UUID) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[i].turns = (pages[i].turns + 1) % 4
    }

    func remove(_ id: UUID) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        pages.remove(at: i)
        selected = pages.isEmpty ? nil : pages[min(i, pages.count - 1)].id
    }

    func clear() { pages = []; selected = nil; message = nil }

    // MARK: Saving

    /// All pages as one PDF. PDF pages are copied as they are, so their text stays text.
    func pdf() -> PDFDocument {
        let out = PDFDocument()
        for page in pages {
            switch page.content {
            case let .pdf(doc, index):
                guard let copy = doc.page(at: index)?.copy() as? PDFPage else { continue }
                copy.rotation = (copy.rotation + page.turns * 90) % 360
                out.insert(copy, at: out.pageCount)
            case let .picture(url):
                guard let image = Picture.load(url, maxPixels: smaller ? 1650 : nil).flatMap({ Picture.turned($0, page.turns) }),
                      let data = Picture.pdfPage(smaller ? Picture.recompressed(image) ?? image : image, paper: paper),
                      let made = PDFDocument(data: data)?.page(at: 0) else { continue }
                out.insert(made, at: out.pageCount)
            }
        }
        return out
    }

    enum Join { case down, across }

    /// All pages as one picture, stacked or side by side. Everything is scaled to the same width
    /// (or height), so nothing is cropped and no gaps show.
    func picture(_ join: Join) -> CGImage? {
        let images: [CGImage] = pages.compactMap { page in
            switch page.content {
            case let .picture(url): return Picture.load(url, maxPixels: nil).flatMap { Picture.turned($0, page.turns) }
            case let .pdf(doc, index): return doc.page(at: index).flatMap { Picture.render($0, scale: 2) }.flatMap { Picture.turned($0, page.turns) }
            }
        }
        return Picture.join(images, join)
    }
}

/// Picture work: reading with the camera's orientation applied, turning, joining, one-page PDFs.
enum Picture {
    static func load(_ url: URL, maxPixels: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let upright = (info?[kCGImagePropertyOrientation] as? Int ?? 1) == 1
        let longest = max(info?[kCGImagePropertyPixelWidth] as? Int ?? 0, info?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        // An upright picture at full size is read as it is: a JPEG then goes into the PDF without being compressed again.
        if upright, maxPixels == nil || longest <= maxPixels! { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixels ?? longest, max(longest, 1)),
        ] as CFDictionary)
    }

    static func context(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func turned(_ image: CGImage, _ turns: Int) -> CGImage? {
        guard turns % 4 != 0 else { return image }
        let sideways = turns % 2 == 1
        let (w, h) = (sideways ? image.height : image.width, sideways ? image.width : image.height)
        guard let c = context(w, h) else { return nil }
        c.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        c.rotate(by: -CGFloat(turns) * .pi / 2)
        c.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2, width: CGFloat(image.width), height: CGFloat(image.height)))
        return c.makeImage()
    }

    /// JPEG at a quality that looks the same on screen and prints well at 150 dpi.
    static func recompressed(_ image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        guard CGImageDestinationFinalize(to), let source = CGImageSourceCreateWithData(data, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// The picture as a one-page PDF: its own shape, or centred on paper turned the picture's way.
    static func pdfPage(_ image: CGImage, paper: Paper) -> Data? {
        let shape = CGSize(width: image.width, height: image.height)
        var box = CGRect(origin: .zero, size: shape)
        var place = box
        if let size = paper.size {
            let wide = shape.width > shape.height
            box.size = wide ? CGSize(width: size.height, height: size.width) : size
            let room = box.insetBy(dx: 24, dy: 24)
            let scale = min(room.width / shape.width, room.height / shape.height)
            place = CGRect(x: box.midX - shape.width * scale / 2, y: box.midY - shape.height * scale / 2, width: shape.width * scale, height: shape.height * scale)
        } else {
            // 150 dpi, so a phone photo opens at a page-like size and not two metres wide.
            box.size = CGSize(width: shape.width * 72 / 150, height: shape.height * 72 / 150)
            place = box
        }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        c.beginPDFPage(nil)
        c.interpolationQuality = .high
        c.draw(image, in: place)
        c.endPDFPage()
        c.closePDF()
        return data as Data
    }

    static func render(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let size = page.bounds(for: .mediaBox).size
        let sideways = page.rotation % 180 != 0
        let shown = sideways ? CGSize(width: size.height, height: size.width) : size
        guard let c = context(Int(shown.width * scale), Int(shown.height * scale)) else { return nil }
        c.setFillColor(.white)
        c.fill(CGRect(x: 0, y: 0, width: shown.width * scale, height: shown.height * scale))
        c.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: c)
        return c.makeImage()
    }

    static func join(_ images: [CGImage], _ join: Pile.Join) -> CGImage? {
        guard let first = images.first else { return nil }
        // Scale to the largest shared side, but keep the result within what a picture file can hold.
        let shared = images.map { join == .down ? $0.width : $0.height }.max() ?? first.width
        func length(_ i: CGImage, _ side: Int) -> Int {
            join == .down ? Int((Double(i.height) * Double(side) / Double(i.width)).rounded()) : Int((Double(i.width) * Double(side) / Double(i.height)).rounded())
        }
        var side = shared
        let total = images.reduce(0) { $0 + length($1, side) }
        if total > 30_000 { side = max(1, side * 30_000 / total) }
        let lengths = images.map { length($0, side) }
        let sum = lengths.reduce(0, +)
        guard let c = join == .down ? context(side, sum) : context(sum, side) else { return nil }
        c.interpolationQuality = .high
        var at = 0
        for (image, long) in zip(images, lengths) {
            // Core Graphics counts from the bottom, so the first picture goes in at the top.
            c.draw(image, in: join == .down ? CGRect(x: 0, y: sum - at - long, width: side, height: long) : CGRect(x: at, y: 0, width: long, height: side))
            at += long
        }
        return c.makeImage()
    }

    static func write(_ image: CGImage, to url: URL) -> Bool {
        let type: UTType = url.pathExtension.lowercased() == "png" ? .png : .jpeg
        guard let to = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(to)
    }
}
