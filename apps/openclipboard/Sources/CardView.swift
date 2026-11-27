import AppKit
import SwiftUI

/// Colours for card headers and pinboards.
enum Palette {
    static func tint(for kind: ClipKind) -> Color {
        switch kind {
        case .text: return Color(red: 0.29, green: 0.45, blue: 0.93)
        case .link: return Color(red: 0.13, green: 0.62, blue: 0.40)
        case .code: return Color(red: 0.52, green: 0.35, blue: 0.90)
        case .color: return .gray
        case .image: return Color(red: 0.90, green: 0.32, blue: 0.45)
        case .file: return Color(red: 0.92, green: 0.56, blue: 0.12)
        }
    }

    static let boards: [Color] = [
        Color(red: 0.93, green: 0.30, blue: 0.30), Color(red: 0.96, green: 0.65, blue: 0.14),
        Color(red: 0.20, green: 0.70, blue: 0.40), Color(red: 0.22, green: 0.52, blue: 0.96),
        Color(red: 0.60, green: 0.38, blue: 0.92), Color(red: 0.92, green: 0.35, blue: 0.65),
        Color(red: 0.15, green: 0.66, blue: 0.72), Color(red: 0.55, green: 0.55, blue: 0.58),
    ]

    static func board(_ index: Int) -> Color { boards[index % boards.count] }

    /// Black or white, whichever reads better on `color`.
    static func readableText(on color: NSColor) -> Color {
        guard let rgb = color.usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return luminance > 0.62 ? .black : .white
    }
}

/// Shared text helpers for cards and the preview.
enum ClipText {
    private static let ageFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    static func age(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        return seconds < 30 ? "just now" : ageFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func footer(_ item: ClipItem) -> String {
        switch item.kind {
        case .image:
            if let w = item.pixelWidth, let h = item.pixelHeight { return "\(w) × \(h)" }
            return "Image"
        case .file:
            let n = item.filePaths?.count ?? 0
            return n == 1 ? "1 file" : "\(n) files"
        case .link:
            return URL(string: item.text)?.host ?? "Link"
        case .color:
            return rgbString(item.text) ?? item.text
        case .text, .code:
            let lines = item.text.split(separator: "\n", omittingEmptySubsequences: false).count
            let chars = "\(item.text.count) characters"
            return lines > 1 ? "\(lines) lines · \(chars)" : chars
        }
    }

    static func rgbString(_ hex: String) -> String? {
        guard let c = ClipClassifier.color(from: hex)?.usingColorSpace(.sRGB) else { return nil }
        return "rgb(\(Int(round(c.redComponent * 255))), \(Int(round(c.greenComponent * 255))), \(Int(round(c.blueComponent * 255))))"
    }

    static func preview(_ text: String, limit: Int = 700) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > limit ? String(trimmed.prefix(limit)) + "…" : trimmed
    }
}

/// One card on Liquid Glass: a type chip, age, shortcut and source app on top, the content, and a footer.
struct ClipCard: View {
    let item: ClipItem
    let imageURL: URL?
    /// 0–8 shows the ⌘1–⌘9 shortcut badge.
    let shortcutIndex: Int?
    let isSelected: Bool
    /// Draw on a solid background instead of glass. Used for the drag image,
    /// because the snapshot SwiftUI takes for a drag can't capture glass and
    /// came out with half the card missing.
    var solid = false
    /// Text size from `TextScale`; the card grows with it so the same amount of text fits.
    var scale: CGFloat = 1

    /// Card size at 100% text.
    static let baseSize = CGSize(width: 260, height: 256)

    static func size(scale: CGFloat) -> CGSize {
        CGSize(width: (baseSize.width * scale).rounded(), height: (baseSize.height * scale).rounded())
    }

    /// A point size at the current text scale.
    private func s(_ points: CGFloat) -> CGFloat { points * scale }

    private var swatch: NSColor? { item.kind == .color ? ClipClassifier.color(from: item.text.trimmingCharacters(in: .whitespacesAndNewlines)) : nil }
    private var headerFill: Color { swatch.map { Color(nsColor: $0) } ?? Palette.tint(for: item.kind) }
    private var headerText: Color { swatch.map(Palette.readableText(on:)) ?? .white }

    static let cornerRadius: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(ClipText.footer(item))
                .font(.system(size: s(11)))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: s(26))
        }
        .frame(width: Self.size(scale: scale).width, height: Self.size(scale: scale).height)
        // A soft wash of the type's colour across the top of the glass.
        .background(
            LinearGradient(
                colors: [headerFill.opacity(0.45), headerFill.opacity(0)],
                startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)))
        .clipShape(shape)
        .modifier(CardSurface(shape: shape, solid: solid))
        .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
        .shadow(color: .black.opacity(isSelected ? 0.28 : 0.12), radius: isSelected ? 18 : 6, y: isSelected ? 10 : 3)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Label(item.kind.title, systemImage: item.kind.symbol)
                .font(.system(size: s(12), weight: .semibold))
                .foregroundStyle(headerText)
                .padding(.horizontal, 9)
                .frame(height: s(24))
                .background(headerFill, in: Capsule())
            Text(ClipText.age(item.copiedAt))
                .font(.system(size: s(11)))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let shortcutIndex {
                Text("⌘\(shortcutIndex + 1)")
                    .font(.system(size: s(11), weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            if let icon = MediaCache.appIcon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: s(26), height: s(26))
                    .help(item.sourceApp ?? "")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text:
            Text(ClipText.preview(item.text))
                .font(.system(size: s(14)))
                .lineLimit(9)
                .padding(12)
        case .code:
            Text(ClipText.preview(item.text))
                .font(.system(size: s(13), design: .monospaced))
                .lineLimit(10)
                .padding(12)
        case .link:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "globe").font(.system(size: s(24))).foregroundStyle(Palette.tint(for: .link))
                Text(URL(string: item.text)?.host ?? item.text)
                    .font(.system(size: s(17), weight: .semibold)).lineLimit(2)
                Text(item.text).font(.system(size: s(12))).foregroundStyle(.secondary).lineLimit(4)
            }
            .padding(10)
        case .color:
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: swatch ?? .gray))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
                    .frame(height: s(104))
                Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                    .font(.system(size: s(17), weight: .semibold, design: .monospaced))
            }
            .padding(12)
        case .image:
            Color.clear.overlay(
                Group {
                    if let url = imageURL, let thumb = MediaCache.thumbnail(at: url) {
                        Image(nsImage: thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 10)
            .padding(.top, 8)
        case .file:
            let paths = item.filePaths ?? []
            VStack(spacing: 6) {
                if let first = paths.first {
                    FileThumbnail(path: first, maxPixels: 400)
                        .frame(maxWidth: .infinity)
                        .frame(height: s(112))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    Text(paths.count == 1 ? (first as NSString).lastPathComponent : "\((first as NSString).lastPathComponent) and \(paths.count - 1) more")
                        .font(.system(size: s(14), weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    Text((first as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: s(11))).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(10)
        }
    }
}

/// The card's background: Liquid Glass normally, solid for drag images.
private struct CardSurface<S: Shape>: ViewModifier {
    let shape: S
    let solid: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if solid {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape)
        } else {
            content.readableBacking(shape, opacity: 0.55).liquidGlass(shape, interactive: true)
        }
    }
}

/// The large preview shown above the cards (space or ⌘Y).
struct ClipPreview: View {
    let item: ClipItem
    let imageURL: URL?
    /// Text size from `TextScale`.
    var scale: CGFloat = 1

    private func s(_ points: CGFloat) -> CGFloat { points * scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(item.kind.title, systemImage: item.kind.symbol).font(.system(size: s(13), weight: .semibold))
                Text([item.sourceApp, ClipText.age(item.copiedAt), ClipText.footer(item)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: s(13)))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("space or esc to close preview").font(.system(size: s(11))).foregroundStyle(.secondary)
            }
            body(for: item)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(20)
        .readableBacking(RoundedRectangle(cornerRadius: 26, style: .continuous), opacity: 0.7)
        .liquidGlass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
    }

    @ViewBuilder
    private func body(for item: ClipItem) -> some View {
        switch item.kind {
        case .text, .code, .link:
            ScrollView {
                Text(item.text)
                    .font(item.kind == .code ? .system(size: s(13), design: .monospaced) : .system(size: s(14)))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .color:
            HStack(spacing: 20) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: ClipClassifier.color(from: item.text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .gray))
                    .frame(width: s(200), height: s(200))
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.text.uppercased()).font(.system(size: s(22), weight: .semibold, design: .monospaced))
                    Text(ClipText.rgbString(item.text) ?? "").font(.system(size: s(15), design: .monospaced)).foregroundStyle(.secondary)
                }
            }
        case .image:
            if let url = imageURL, let image = MediaCache.thumbnail(at: url, maxPixels: 2400) {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .file:
            FilePreviewBody(paths: item.filePaths ?? [], scale: scale)
        }
    }
}
