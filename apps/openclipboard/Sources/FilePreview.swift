import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// What a copied file looks like inside: an image, a Quick Look thumbnail
/// (PDFs, documents, videos…), or its text.
@MainActor
enum FileContent {
    /// Text files larger than this show a thumbnail instead of their contents.
    static let maxTextBytes = 512 * 1024

    static func type(of url: URL) -> UTType? {
        (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
    }

    static func isImage(_ url: URL) -> Bool { type(of: url)?.conforms(to: .image) ?? false }

    /// The file's text, if it is a reasonably small text or source file.
    static func text(of url: URL) -> String? {
        guard let type = type(of: url), type.conforms(to: .text) || type.conforms(to: .sourceCode),
              let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              size <= maxTextBytes
        else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private static let cache = NSCache<NSString, NSImage>()

    /// An image of the file no larger than `maxPixels`: the image itself for
    /// image files, otherwise Quick Look's thumbnail. `nil` if neither works.
    static func thumbnail(for url: URL, maxPixels: CGFloat) async -> NSImage? {
        let key = "\(url.path)#\(Int(maxPixels))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var image: NSImage?
        if isImage(url) {
            image = MediaCache.thumbnail(at: url, maxPixels: Int(maxPixels))
        } else {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: maxPixels, height: maxPixels),
                scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
        if let image { cache.setObject(image, forKey: key) }
        return image
    }
}

/// Shows a file's thumbnail once it has loaded, its Finder icon until then
/// (or for good, when the file has no preview or no longer exists).
///
/// An AppKit image view rather than SwiftUI `@State`: the Command Line Tools
/// can't expand SwiftUI's macros, so this builds without Xcode.
struct FileThumbnail: NSViewRepresentable {
    let path: String
    let maxPixels: CGFloat

    final class Coordinator {
        var path: String?
        var task: Task<Void, Never>?
    }

    /// Takes whatever size SwiftUI gives it instead of the image's own size.
    final class FlexibleImageView: NSImageView {
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSImageView {
        let view = FlexibleImageView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.path != path else { return }
        coordinator.path = path
        coordinator.task?.cancel()

        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 96, height: 96)
        view.image = icon
        view.imageScaling = .scaleProportionallyDown

        guard FileManager.default.fileExists(atPath: path) else { return }
        let path = self.path, maxPixels = self.maxPixels
        coordinator.task = Task { @MainActor in
            guard let image = await FileContent.thumbnail(for: URL(fileURLWithPath: path), maxPixels: maxPixels),
                  !Task.isCancelled, coordinator.path == path
            else { return }
            view.image = image
            view.imageScaling = .scaleProportionallyUpOrDown
        }
    }
}

/// The large preview of a file item: the file itself when there is one file,
/// a list with thumbnails when there are several.
struct FilePreviewBody: View {
    let paths: [String]
    /// Text size from `TextScale`.
    var scale: CGFloat = 1

    var body: some View {
        if paths.count == 1, let path = paths.first {
            single(path)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 16) {
                    ForEach(paths, id: \.self) { path in
                        VStack(spacing: 6) {
                            FileThumbnail(path: path, maxPixels: 360).frame(height: 140)
                            fileLabel(path)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func single(_ path: String) -> some View {
        let url = URL(fileURLWithPath: path)
        VStack(spacing: 10) {
            if !FileManager.default.fileExists(atPath: path) {
                Label("This file has been moved or deleted.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let text = FileContent.text(of: url) {
                ScrollView {
                    Text(text)
                        .font(.system(size: 13 * scale, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                FileThumbnail(path: path, maxPixels: 2400)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            fileLabel(path)
        }
    }

    private func fileLabel(_ path: String) -> some View {
        VStack(spacing: 2) {
            Text((path as NSString).lastPathComponent).font(.system(size: 13 * scale, weight: .semibold)).lineLimit(2)
            Text((path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 11 * scale)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
        }
        .multilineTextAlignment(.center)
    }
}
