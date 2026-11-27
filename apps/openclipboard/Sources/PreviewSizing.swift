import AppKit
import ImageIO

/// Works out how big the preview panel should be for an item, so a one-line
/// copy gets a small panel and a large image gets a large one.
///
/// Sizes are the whole panel (content plus header and padding), clamped to
/// `limit`. Long content scrolls inside the panel rather than growing past it.
@MainActor
enum PreviewSizing {
    /// Space around the content: 20 pt padding on each side, plus the header row and its gap.
    static let chrome = CGSize(width: 40, height: 40 + 20 + 10)
    /// Narrowest panel, so the header row fits.
    static let minContentWidth: CGFloat = 420
    /// Wider than this, text gets hard to read; it wraps instead.
    static let maxTextWidth: CGFloat = 900
    /// Height of a file's name and folder under its preview.
    nonisolated static let fileLabelHeight: CGFloat = 46

    static func textFont(_ scale: CGFloat) -> NSFont { NSFont.systemFont(ofSize: 14 * scale) }
    static func codeFont(_ scale: CGFloat) -> NSFont { NSFont.monospacedSystemFont(ofSize: 13 * scale, weight: .regular) }

    /// - Parameter scale: the text size from `TextScale`; text is measured at that size.
    static func size(for item: ClipItem, imageURL: URL?, limit: CGSize, scale: CGFloat = 1) -> CGSize {
        let chrome = CGSize(width: Self.chrome.width, height: Self.chrome.height + 20 * (scale - 1))
        let maxContent = CGSize(width: limit.width - chrome.width, height: limit.height - chrome.height)
        let fileLabelHeight = Self.fileLabelHeight * scale
        let content: CGSize
        switch item.kind {
        case .text, .link:
            content = textSize(item.text, font: textFont(scale), max: maxContent)
        case .code:
            content = textSize(item.text, font: codeFont(scale), max: maxContent)
        case .color:
            content = CGSize(width: 460 * scale, height: 200 * scale)
        case .image:
            let pixels = CGSize(width: item.pixelWidth ?? 800, height: item.pixelHeight ?? 600)
            content = imageSize(pixels: pixels, max: maxContent)
        case .file:
            content = fileSize(item.filePaths ?? [], max: maxContent, scale: scale, labelHeight: fileLabelHeight)
        }
        return CGSize(
            width: min(max(content.width, minContentWidth), maxContent.width) + chrome.width,
            height: min(content.height, maxContent.height) + chrome.height)
    }

    /// Text laid out as the preview lays it out: as wide as its longest line
    /// (up to `maxTextWidth`), then as tall as the wrapped text.
    static func textSize(_ text: String, font: NSFont, max: CGSize) -> CGSize {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(400)
        let longest = lines.map { (String($0) as NSString).size(withAttributes: attributes).width }.max() ?? 0
        let width = min(ceil(longest) + 8, maxTextWidth, max.width)
        // Measuring a huge copy is slow and pointless; it scrolls anyway.
        let measured = text.count > 20_000 ? String(text.prefix(20_000)) : text
        let bounds = (measured as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
        return CGSize(width: width, height: ceil(bounds.height) + 4)
    }

    /// An image at its natural size on screen (pixels ÷ the screen's scale),
    /// shrunk to fit if needed, never enlarged.
    static func imageSize(pixels: CGSize, max: CGSize, scale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2) -> CGSize {
        let natural = CGSize(width: pixels.width / scale, height: pixels.height / scale)
        guard natural.width > 0, natural.height > 0 else { return CGSize(width: 480, height: 320) }
        let fit = min(1, max.width / natural.width, max.height / natural.height)
        return CGSize(width: natural.width * fit, height: natural.height * fit)
    }

    static func fileSize(_ paths: [String], max: CGSize, scale: CGFloat = 1, labelHeight: CGFloat = fileLabelHeight) -> CGSize {
        guard paths.count == 1, let path = paths.first else {
            let columns = Swift.min(Swift.max(paths.count, 1), 4)
            let rows = (paths.count + columns - 1) / columns
            return CGSize(width: CGFloat(columns) * 196, height: CGFloat(rows) * 210)
        }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else { return CGSize(width: 420, height: 120) }
        if let text = FileContent.text(of: url) {
            let size = textSize(text, font: codeFont(scale), max: CGSize(width: max.width, height: max.height - labelHeight))
            return CGSize(width: size.width, height: size.height + labelHeight)
        }
        if FileContent.isImage(url), let pixels = imagePixels(url) {
            let size = imageSize(pixels: pixels, max: CGSize(width: max.width, height: max.height - labelHeight))
            return CGSize(width: size.width, height: size.height + labelHeight)
        }
        // Documents, PDFs, videos: a Quick Look thumbnail of a sensible size.
        return CGSize(width: 560, height: 420 + labelHeight)
    }

    /// An image file's pixel size, read from its header without decoding it.
    static func imagePixels(_ url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat
        else { return nil }
        return CGSize(width: w, height: h)
    }
}
