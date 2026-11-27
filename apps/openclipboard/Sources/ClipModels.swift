import AppKit

/// What a copy is, which decides how its card looks and how it is pasted back.
enum ClipKind: String, Codable, CaseIterable {
    case text, link, code, color, image, file

    var title: String {
        switch self {
        case .text: return "Text"
        case .link: return "Link"
        case .code: return "Code"
        case .color: return "Colour"
        case .image: return "Image"
        case .file: return "File"
        }
    }

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    /// Whether the item is text underneath (so plain-text paste and RTF apply).
    var isTextual: Bool { [.text, .link, .code, .color].contains(self) }
}

/// One remembered copy, in history or pinned to a board.
///
/// Decoding is lenient on purpose: every field added after version 1 is
/// optional, so an older history file still loads instead of failing and
/// being replaced by an empty one.
struct ClipItem: Codable, Identifiable, Equatable {
    let id: UUID
    var kind: ClipKind
    /// The plain text. For files, their paths, one per line. Empty for images.
    var text: String
    /// Rich-text version, when the source app offered one (pasted by ⏎, skipped by ⇧⏎).
    var rtf: Data?
    /// File name of the stored PNG under the images folder.
    var imageFile: String?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var filePaths: [String]?
    /// SHA-256 of the image bytes, used to spot the same image copied twice.
    var contentHash: String?
    var copiedAt: Date
    var sourceApp: String?
    var sourceBundleID: String?
    /// `nil` = in history (ages out). Set = pinned to that board (kept until deleted).
    var pinboardID: UUID?

    init(
        id: UUID = UUID(), kind: ClipKind, text: String, rtf: Data? = nil,
        imageFile: String? = nil, pixelWidth: Int? = nil, pixelHeight: Int? = nil,
        filePaths: [String]? = nil, contentHash: String? = nil, copiedAt: Date = Date(),
        sourceApp: String? = nil, sourceBundleID: String? = nil, pinboardID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.rtf = rtf
        self.imageFile = imageFile
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.filePaths = filePaths
        self.contentHash = contentHash
        self.copiedAt = copiedAt
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.pinboardID = pinboardID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        let rawKind = try c.decodeIfPresent(String.self, forKey: .kind)
        kind = rawKind.flatMap(ClipKind.init(rawValue:)) ?? ClipClassifier.kind(ofText: text)
        rtf = try c.decodeIfPresent(Data.self, forKey: .rtf)
        imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight)
        filePaths = try c.decodeIfPresent([String].self, forKey: .filePaths)
        contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
        copiedAt = try c.decodeIfPresent(Date.self, forKey: .copiedAt) ?? Date()
        sourceApp = try c.decodeIfPresent(String.self, forKey: .sourceApp)
        sourceBundleID = try c.decodeIfPresent(String.self, forKey: .sourceBundleID)
        pinboardID = try c.decodeIfPresent(UUID.self, forKey: .pinboardID)
    }

    /// Two items with the same key are the same copy (used to de-duplicate).
    var dedupeKey: String {
        kind == .image ? "image:\(contentHash ?? id.uuidString)" : "\(kind == .file ? "file" : "text"):\(text)"
    }
}

/// A named, coloured collection of pinned copies.
struct Pinboard: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var colorIndex: Int
}

/// The on-disk format (`library.json`).
struct LibraryFile: Codable {
    var version = 2
    var items: [ClipItem]
    var pinboards: [Pinboard]
}

/// Decides what kind of text a copy is.
enum ClipClassifier {
    static func kind(ofText text: String) -> ClipKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if color(from: trimmed) != nil { return .color }
        if linkURL(from: trimmed) != nil { return .link }
        if looksLikeCode(text) { return .code }
        return .text
    }

    /// An http(s) URL with a host and no spaces, or `nil`.
    static func linkURL(from text: String) -> URL? {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil
        else { return nil }
        return url
    }

    /// `#rgb`, `#rrggbb` or `#rrggbbaa`, or `nil`.
    static func color(from text: String) -> NSColor? {
        guard text.hasPrefix("#") else { return nil }
        let hex = String(text.dropFirst())
        guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit),
              var value = UInt64(hex, radix: 16)
        else { return nil }
        if hex.count == 3 {
            let r = (value >> 8) & 0xF, g = (value >> 4) & 0xF, b = value & 0xF
            value = (r * 17) << 16 | (g * 17) << 8 | (b * 17)
        }
        let hasAlpha = hex.count == 8
        let alpha = hasAlpha ? CGFloat(value & 0xFF) / 255 : 1
        let rgb = hasAlpha ? value >> 8 : value
        return NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha)
    }

    static func looksLikeCode(_ text: String) -> Bool {
        // Symbols that rarely appear in prose, and words that only count alongside them,
        // so "Hi,\nlet me know" stays text.
        let strong = ["{", "};", "=>", "();", "</", "#include", "\t"]
        let weak = ["func ", "def ", "import ", "const ", "SELECT ", "return "]
        let strongHits = strong.filter { text.contains($0) }.count
        let weakHits = weak.filter { text.contains($0) }.count
        let multiline = text.contains("\n")
        return text.hasPrefix("$ ") || strongHits >= 2 || (strongHits >= 1 && (multiline || weakHits >= 1))
    }
}
