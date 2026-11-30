import AppKit
import SwiftUI

/// What the strip is showing: the board, the search text, the selected card,
/// and whether the large preview is open.
@MainActor
final class StripModel: ObservableObject {
    @Published var query = ""
    @Published var selected = 0
    /// `nil` = Clipboard history; otherwise a pinboard.
    @Published var board: UUID?
    @Published var previewing = false
    /// Size of the preview panel, measured from the selected item.
    @Published var previewSize = CGSize(width: 600, height: 400)

    /// The bar is waiting for a new shortcut (after Edit).
    @Published var recordingShortcut = false
    /// Why the last key press couldn't become the shortcut.
    @Published var shortcutError: String?

    func reset() {
        query = ""
        selected = 0
        previewing = false
        recordingShortcut = false
        shortcutError = nil
    }

    func visibleItems(in store: ClipboardStore) -> [ClipItem] {
        let items = store.items(in: board)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.text.localizedCaseInsensitiveContains(query)
                || $0.kind.title.localizedCaseInsensitiveContains(query)
                || ($0.sourceApp?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }
}

/// Everything the strip can ask its controller to do.
struct StripActions {
    var pick: (ClipItem, _ plain: Bool) -> Void
    var copyOnly: (ClipItem) -> Void
    var preview: (ClipItem) -> Void
    var delete: (ClipItem) -> Void
    var pin: (ClipItem, Pinboard) -> Void
    var pinToNewBoard: (ClipItem) -> Void
    var selectBoard: (UUID?) -> Void
    var newBoard: () -> Void
    var renameBoard: (Pinboard) -> Void
    var deleteBoard: (Pinboard) -> Void
    var dragStarted: () -> Void
    var editShortcut: () -> Void
    var cancelShortcutEdit: () -> Void
    var resetShortcut: () -> Void
    var smallerText: () -> Void
    var biggerText: () -> Void
}

/// The strip: floating search, pinboard tabs and key hints over a row of cards. No background of its own.
struct StripView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var model: StripModel
    @ObservedObject var shortcuts: ShortcutStore
    @ObservedObject var textScale: TextScale
    let actions: StripActions

    /// How much bigger the selected card is drawn.
    static let selectedScale: CGFloat = 1.12
    /// Height of the cards row: room for the enlarged selected card and its shadow.
    static func cardsHeight(scale: CGFloat) -> CGFloat {
        ClipCard.size(scale: scale).height * selectedScale + 28
    }
    /// Height of the search box, tab pill and key-hint pill.
    static func barHeight(scale: CGFloat) -> CGFloat { (36 * scale).rounded() }
    /// Height of the whole strip. Changes only with the text size: the preview
    /// has its own window, so opening it never resizes the strip.
    static func baseHeight(scale: CGFloat) -> CGFloat {
        12 + barHeight(scale: scale) + 10 + cardsHeight(scale: scale) + 12
    }

    private var barHeight: CGFloat { Self.barHeight(scale: textScale.value) }
    /// Text size in the control bar.
    private var barFont: CGFloat { 15 * textScale.value }

    var body: some View {
        let items = model.visibleItems(in: store)
        VStack(alignment: .leading, spacing: 10) {
            toolbar
            Group {
                if items.isEmpty {
                    emptyState
                } else {
                    cards(items)
                }
            }
            .frame(height: Self.cardsHeight(scale: textScale.value))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            searchField.frame(width: 280 * textScale.value)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    boardTab(nil, name: "Clipboard", color: nil)
                    ForEach(store.pinboards) { board in
                        boardTab(board.id, name: board.name, color: Palette.board(board.colorIndex))
                            .contextMenu {
                                Button("Rename…") { actions.renameBoard(board) }
                                Button("Delete Pinboard…", role: .destructive) { actions.deleteBoard(board) }
                            }
                    }
                    Button(action: actions.newBoard) {
                        Image(systemName: "plus").font(.system(size: barFont, weight: .semibold))
                            .frame(width: barHeight * 0.9, height: barHeight * 0.9)
                    }
                    .buttonStyle(.plain)
                    .help("New pinboard")
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
            // Size the tab row to its tabs so the hints sit right after them;
            // it still scrolls if there are more boards than fit.
            .fixedSize(horizontal: true, vertical: false)
            // Glass goes outside the scroll view, or the scroll view clips its shadow
            // into a visible square.
            .controlGlass(Capsule())
            hints
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: barHeight)
    }

    private var searchField: some View {
        // Drawn, not a real text field: the strip reads keys itself so arrows,
        // Return and Space keep working while you type.
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            if model.query.isEmpty {
                Text("Search").foregroundStyle(.secondary)
            } else {
                Text(model.query).lineLimit(1).truncationMode(.head)
            }
            Rectangle().fill(Color.accentColor).frame(width: 1.5, height: barFont)
            Spacer(minLength: 0)
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    model.selected = 0
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: barFont))
        .padding(.horizontal, 8)
        .frame(height: barHeight)
        .controlGlass(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func boardTab(_ id: UUID?, name: String, color: Color?) -> some View {
        let isCurrent = model.board == id
        return Button { actions.selectBoard(id) } label: {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(color).frame(width: barFont * 0.66, height: barFont * 0.66)
                } else {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: barFont * 0.93))
                }
                Text(name).font(.system(size: barFont, weight: isCurrent ? .semibold : .regular))
                Text("\(store.items(in: id).count)").font(.system(size: barFont * 0.8)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: barHeight * 0.9)
            .background(isCurrent ? Color.accentColor.opacity(0.22) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var hints: some View {
        HStack(spacing: 14) {
            if !Paster.isTrusted && !Demo.isOn {  // the demo shows the strip as it looks once set up
                Text("Auto-paste is off: picking copies, then press ⌘V")
                    .foregroundStyle(.orange)
            }
            ForEach(Self.keyHints, id: \.key) { hint in
                HStack(spacing: 4) {
                    Text(hint.key).fontWeight(.semibold)
                    Text(hint.action).foregroundStyle(Color.primary.opacity(0.7))
                }
            }
            Divider().frame(height: 14)
            shortcutEditor
            if !model.recordingShortcut {
                Divider().frame(height: 14)
                textSizeControl
            }
        }
        .font(.system(size: barFont))
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: barHeight)
        .controlGlass(Capsule())
    }

    /// "⌃⌘Z opens [Edit]", or, after Edit, the recorder: it takes the next key
    /// press as the new shortcut. Esc cancels.
    @ViewBuilder
    private var shortcutEditor: some View {
        if model.recordingShortcut {
            HStack(spacing: 8) {
                Text("Press new shortcut…")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
                if let error = model.shortcutError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                } else {
                    Text("needs ⌃ or ⌥ · esc cancels").foregroundStyle(Color.primary.opacity(0.7))
                }
                if shortcuts.current != .default {
                    pillButton("Reset to \(Shortcut.default.label)", action: actions.resetShortcut)
                }
                pillButton("Cancel", action: actions.cancelShortcutEdit)
            }
        } else {
            HStack(spacing: 6) {
                Text(shortcuts.current.label).fontWeight(.semibold)
                Text("opens").foregroundStyle(Color.primary.opacity(0.7))
                pillButton("Edit", action: actions.editShortcut)
                    .help("Change the shortcut that opens OpenClipboard")
            }
        }
    }

    /// A− 100% A+: text size for cards, bar and preview (also ⌘− / ⌘+, ⌘0 resets).
    private var textSizeControl: some View {
        HStack(spacing: 6) {
            iconButton("textformat.size.smaller", enabled: textScale.canShrink, action: actions.smallerText)
                .help("Smaller text (⌘−)")
            Text(textScale.percentLabel)
                .monospacedDigit()
                .foregroundStyle(Color.primary.opacity(0.7))
                .frame(minWidth: 40 * textScale.value)
            iconButton("textformat.size.larger", enabled: textScale.canGrow, action: actions.biggerText)
                .help("Bigger text (⌘+), ⌘0 resets")
        }
    }

    private func iconButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: barFont, weight: .semibold))
                .frame(width: barHeight * 0.85, height: barHeight * 0.75)
                .background(Color.primary.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .padding(.horizontal, 9)
                .frame(height: barHeight * 0.78)
                .background(Color.accentColor, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // Solid accent with white text: readable on the dark and light backings alike.
        .foregroundStyle(.white)
    }

    private static let keyHints: [(key: String, action: String)] = [
        ("⏎", "paste"), ("⇧⏎", "plain"), ("space", "preview"), ("⇥", "boards"), ("⌘C", "copy"), ("esc", "close"),
    ]

    // MARK: Cards

    private var emptyState: some View {
        let message: String
        if !model.query.isEmpty {
            message = "No copies match “\(model.query)”."
        } else if let id = model.board, let board = store.pinboards.first(where: { $0.id == id }) {
            message = "Nothing pinned to \(board.name) yet. Right-click any card → Pin to → \(board.name)."
        } else {
            message = "Nothing copied yet. Copy something with ⌘C and it will show up here."
        }
        return Text(message)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .controlGlass(Capsule())
            .frame(maxWidth: .infinity)
    }

    private func cards(_ items: [ClipItem]) -> some View {
        GeometryReader { viewport in
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .center, spacing: 16) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isSelected = index == model.selected
                        ClipCard(
                            item: item, imageURL: store.imageURL(for: item),
                            shortcutIndex: index < 9 ? index : nil, isSelected: isSelected,
                            scale: textScale.value)
                            .scaleEffect(isSelected ? Self.selectedScale : 1)
                            .zIndex(isSelected ? 1 : 0)
                            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isSelected)
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture { actions.pick(item, false) }
                            .onDrag {
                                actions.dragStarted()
                                return dragProvider(for: item)
                            } preview: {
                                ClipCard(
                                    item: item, imageURL: store.imageURL(for: item),
                                    shortcutIndex: nil, isSelected: false, solid: true,
                                    scale: textScale.value)
                            }
                            .contextMenu { menu(for: item) }
                    }
                }
                // Room for the first or last card to grow without being clipped.
                .padding(.horizontal, ClipCard.size(scale: textScale.value).width * (Self.selectedScale - 1) / 2 + 10)
                // At least as wide as the screen, so a short row sits in the middle;
                // a longer row scrolls as usual.
                .frame(minWidth: viewport.size.width, maxHeight: .infinity)
            }
            .onChange(of: model.selected) { _, newValue in
                guard newValue < items.count else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(items[newValue].id, anchor: .center)
                }
            }
            .onChange(of: model.query) { _, _ in
                if let first = items.first { proxy.scrollTo(first.id, anchor: .leading) }
            }
            .onChange(of: model.board) { _, _ in
                if let first = items.first { proxy.scrollTo(first.id, anchor: .leading) }
            }
        }
        }
    }

    @ViewBuilder
    private func menu(for item: ClipItem) -> some View {
        Button("Paste") { actions.pick(item, false) }
        if item.kind.isTextual {
            Button("Paste as Plain Text") { actions.pick(item, true) }
        }
        Button("Copy") { actions.copyOnly(item) }
        Button("Preview") { actions.preview(item) }
        Divider()
        Menu("Pin to") {
            ForEach(store.pinboards) { board in
                Button(board.name) { actions.pin(item, board) }
            }
            if !store.pinboards.isEmpty { Divider() }
            Button("New Pinboard…") { actions.pinToNewBoard(item) }
        }
        Divider()
        Button(item.pinboardID == nil ? "Delete" : "Remove from Pinboard", role: .destructive) {
            actions.delete(item)
        }
    }

    private func dragProvider(for item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .image:
            if let url = store.imageURL(for: item), let provider = NSItemProvider(contentsOf: url) { return provider }
        case .file:
            if let path = item.filePaths?.first,
               let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: path)) { return provider }
        case .link:
            if let url = URL(string: item.text) { return NSItemProvider(object: url as NSURL) }
        case .text, .code, .color:
            break
        }
        return NSItemProvider(object: item.text as NSString)
    }
}
