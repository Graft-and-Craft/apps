import AppKit
import SwiftUI

/// The preview's own floating window, just above the strip.
///
/// The preview used to live inside the strip window, which then had to grow
/// and shrink. SwiftUI re-lays out a resized window a frame or two late, so the
/// cards visibly jumped. With its own window, the strip never changes size.
final class PreviewPanel: NSPanel {
    /// Room around the preview for its shadow.
    static let margin: CGFloat = 30

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    /// The strip keeps the keyboard; this window only shows and scrolls.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// What the preview window shows: the selected card, full size.
struct PreviewHost: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var model: StripModel
    @ObservedObject var textScale: TextScale = .shared

    var body: some View {
        let items = model.visibleItems(in: store)
        Group {
            if model.selected < items.count {
                let item = items[model.selected]
                ClipPreview(item: item, imageURL: store.imageURL(for: item), scale: textScale.value)
                    .frame(width: model.previewSize.width, height: model.previewSize.height)
            }
        }
        .padding(PreviewPanel.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
