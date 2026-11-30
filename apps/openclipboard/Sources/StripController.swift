import AppKit
import Combine
import SwiftUI

/// A borderless panel that takes keyboard input without activating this app.
///
/// Non-activating matters: the app you were typing in stays the frontmost app,
/// so when the panel closes, ⌘V lands back in it.
final class StripPanel: NSPanel {
    var onResignKey: (() -> Void)?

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
        // No window shadow: macOS would trace it around the cards' own soft
        // shadows and draw a grey halo behind them. Each card has its own shadow.
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

/// Shows and hides the strip, handles its keys and actions, and pastes the picked copy.
@MainActor
final class StripController {
    private let store: ClipboardStore
    private let model = StripModel()
    private let panel = StripPanel()
    private let previewPanel = PreviewPanel()
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var screenFrame: NSRect = .zero
    /// While a dialog of ours is open, losing focus must not close the strip.
    private var keepOpen = false
    /// Open context menus (they take focus briefly).
    private var openMenus = 0
    /// How the strip changes the global hotkey; set by the app delegate, which owns it.
    struct ShortcutHooks {
        /// Registers a shortcut while none is registered; `false` when macOS refuses it.
        var apply: (Shortcut) -> Bool
        /// Unregisters the current hotkey, so pressing it reaches the recorder.
        var suspend: () -> Void
        /// Registers the current hotkey again.
        var resume: () -> Void
    }
    var shortcutHooks: ShortcutHooks?
    /// Watches for the mouse button to come up after a card is dragged out.
    private var dragTimer: Timer?
    private var subscriptions = Set<AnyCancellable>()
    /// The last app other than OpenClipboard to come to the front. Opening the
    /// strip from the Dock or Spotlight brings OpenClipboard forward first, so this
    /// is where a picked card should be pasted.
    private var lastOtherApp: NSRunningApplication?

    static let margin: CGFloat = 12

    init(store: ClipboardStore) {
        self.store = store
        let actions = StripActions(
            pick: { [weak self] item, plain in self?.pick(item, plain: plain) },
            copyOnly: { [weak self] item in self?.copyOnly(item) },
            preview: { [weak self] item in self?.preview(item) },
            delete: { [weak self] item in self?.delete(item) },
            pin: { [weak self] item, board in self?.store.pin(item, to: board) },
            pinToNewBoard: { [weak self] item in self?.newBoard(pinning: item) },
            selectBoard: { [weak self] id in self?.selectBoard(id) },
            newBoard: { [weak self] in self?.newBoard(pinning: nil) },
            renameBoard: { [weak self] board in self?.rename(board) },
            deleteBoard: { [weak self] board in self?.confirmDelete(board) },
            dragStarted: { [weak self] in self?.dragStarted() },
            editShortcut: { [weak self] in self?.startRecordingShortcut() },
            cancelShortcutEdit: { [weak self] in self?.stopRecordingShortcut(keepNew: false) },
            resetShortcut: { [weak self] in self?.resetShortcut() },
            smallerText: { TextScale.shared.smaller() },
            biggerText: { TextScale.shared.bigger() })
        let host = NSHostingView(rootView: StripView(
            store: store, model: model, shortcuts: ShortcutStore.shared, textScale: TextScale.shared,
            actions: actions))
        host.sizingOptions = []
        panel.contentView = host
        panel.onResignKey = { [weak self] in self?.lostFocus() }
        let previewHost = NSHostingView(rootView: PreviewHost(store: store, model: model))
        previewHost.sizingOptions = []
        previewPanel.contentView = previewHost
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastOtherApp = front
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier
            else { return }
            MainActor.assumeIsolated { self?.lastOtherApp = app }
        }
        // A new text size changes the cards' height, so resize the strip (and preview) to match.
        TextScale.shared.$value
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.textScaleChanged() } }
            .store(in: &subscriptions)
        // Re-measure the preview when the selection moves (arrows, search, delete).
        // `@Published` fires before the value changes, so read it on the next turn.
        model.$selected
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.layoutPreview() } }
            .store(in: &subscriptions)

        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openMenus += 1 }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self.map { $0.openMenus = max(0, $0.openMenus - 1) } }
        }
    }

    var isVisible: Bool { panel.isVisible }

    /// For `--demo-shot`: the strip's window, so the demo can put a backdrop behind it and capture both.
    var demoWindow: NSWindow { panel }

    func toggle() {
        isVisible ? hide() : show()
    }

    /// - Parameter activating: pass `true` when the app was just opened from
    ///   Spotlight or Finder. The panel then only gets keyboard focus if this app
    ///   is brought forward too. The hotkey path leaves it `false`, so the app you
    ///   were typing in stays in front.
    func show(activating: Bool = false) {
        if activating { NSApp.activate(ignoringOtherApps: true) }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? lastOtherApp : front
        stopRecordingShortcut(keepNew: false)  // before reset, so the old hotkey comes back
        model.reset()
        if let board = model.board, !store.pinboards.contains(where: { $0.id == board }) { model.board = nil }

        screenFrame = screenUnderMouse().visibleFrame
        panel.setFrame(stripFrame(), display: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func hide() {
        // Undo a drag's see-through state, after the strip is off screen so it
        // can't flash back. `show()` resets the position.
        defer {
            panel.alphaValue = 1
            panel.ignoresMouseEvents = false
        }
        guard panel.isVisible else { return }
        stopRecordingShortcut(keepNew: false)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        setPreview(false)
        panel.orderOut(nil)
    }

    private func lostFocus() {
        // Context menus and our own dialogs take focus for a moment; wait and re-check.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, !self.keepOpen, self.openMenus == 0, !self.panel.isKeyWindow else { return }
            self.hide()
        }
    }

    /// The strip's frame: full width along the bottom of the screen, fixed height.
    private func stripFrame() -> NSRect {
        let width = screenFrame.width - Self.margin * 2
        let height = StripView.baseHeight(scale: TextScale.shared.value)
        return NSRect(x: screenFrame.minX + Self.margin, y: screenFrame.minY + Self.margin, width: width, height: height)
    }

    private func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: Actions

    private func pick(_ item: ClipItem, plain: Bool) {
        store.write(item, plain: plain)
        hide()
        previousApp?.activate()
        guard Paster.isTrusted else { return }
        // Give the target app a moment to take keyboard focus back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { Paster.sendCommandV() }
    }

    /// A card is being dragged out. Make the strip invisible and let clicks pass
    /// through so the drop can land on whatever is underneath it, then close it
    /// once the mouse button is released.
    ///
    /// SwiftUI gives no "drag ended" callback, and the drag runs its own event
    /// loop, so this checks the mouse button state instead of waiting for an event.
    private func dragStarted() {
        setPreview(false)
        panel.ignoresMouseEvents = true
        // Fade out while sliding down a little, instead of vanishing at once.
        var lowered = panel.frame
        lowered.origin.y -= 28
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(lowered, display: true)
        }
        dragTimer?.invalidate()
        dragTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, NSEvent.pressedMouseButtons & 1 == 0 else { return }
                self.dragTimer?.invalidate()
                self.dragTimer = nil
                self.hide()
            }
        }
    }

    private func copyOnly(_ item: ClipItem) {
        store.write(item)
        hide()
    }

    private func preview(_ item: ClipItem) {
        if let index = model.visibleItems(in: store).firstIndex(where: { $0.id == item.id }) {
            model.selected = index
        }
        setPreview(true)
    }

    /// Opens or closes the preview. It is a separate window above the strip,
    /// so the strip (and its cards) never changes size or moves.
    private func setPreview(_ on: Bool) {
        guard model.previewing != on else { return }
        if on {
            guard measurePreview() else { return }
            model.previewing = true
            previewPanel.setFrame(previewFrame(), display: true)
            previewPanel.alphaValue = 0
            panel.addChildWindow(previewPanel, ordered: .above)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                previewPanel.animator().alphaValue = 1
            }
        } else {
            model.previewing = false
            panel.removeChildWindow(previewPanel)
            previewPanel.orderOut(nil)
        }
    }

    /// Re-sizes an open preview after the selection moved to a different card.
    private func layoutPreview() {
        guard panel.isVisible, model.previewing else { return }
        guard measurePreview() else {
            setPreview(false)
            return
        }
        previewPanel.setFrame(previewFrame(), display: true)
    }

    /// Centred over the strip, its bottom just above the search box.
    private func previewFrame() -> NSRect {
        let m = PreviewPanel.margin
        let size = model.previewSize
        let strip = panel.frame
        return NSRect(
            x: strip.midX - size.width / 2 - m,
            y: strip.maxY - 4 - m,
            width: size.width + m * 2,
            height: size.height + m * 2)
    }

    /// Sets `model.previewSize` for the selected card.
    /// - Returns: `false` when no card is selected.
    private func measurePreview() -> Bool {
        let items = model.visibleItems(in: store)
        guard model.selected < items.count else { return false }
        let item = items[model.selected]
        let limit = CGSize(
            width: min(screenFrame.width - 80, 1600),
            height: screenFrame.height * 0.85 - StripView.baseHeight(scale: TextScale.shared.value) - 10)
        model.previewSize = PreviewSizing.size(
            for: item, imageURL: store.imageURL(for: item), limit: limit, scale: TextScale.shared.value)
        return true
    }

    private func delete(_ item: ClipItem) {
        store.delete(item)
        let count = model.visibleItems(in: store).count
        model.selected = min(model.selected, max(count - 1, 0))
        if count == 0 { setPreview(false) }
    }

    private func selectBoard(_ id: UUID?) {
        model.board = id
        model.selected = 0
        model.query = ""
        setPreview(false)
    }

    private func cycleBoard(by step: Int) {
        let ids: [UUID?] = [nil] + store.pinboards.map(\.id)
        let current = ids.firstIndex(where: { $0 == model.board }) ?? 0
        selectBoard(ids[(current + step + ids.count) % ids.count])
    }

    private func newBoard(pinning item: ClipItem?) {
        guard let name = askForName(title: "New Pinboard", initial: "") else { return }
        let board = store.addPinboard(named: name)
        if let item { store.pin(item, to: board) }
        selectBoard(board.id)
    }

    private func rename(_ board: Pinboard) {
        guard let name = askForName(title: "Rename Pinboard", initial: board.name) else { return }
        store.rename(board, to: name)
    }

    private func confirmDelete(_ board: Pinboard) {
        let count = store.items(in: board.id).count
        let confirmed = withDialog {
            let alert = NSAlert()
            alert.messageText = "Delete the pinboard “\(board.name)”?"
            alert.informativeText = count == 0
                ? "It's empty."
                : "Its \(count) pinned \(count == 1 ? "copy" : "copies") will be deleted too. This can't be undone."
            alert.addButton(withTitle: "Delete")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn
        }
        guard confirmed else { return }
        store.delete(board)
        if model.board == board.id { selectBoard(nil) }
    }

    private func askForName(title: String, initial: String) -> String? {
        withDialog {
            let alert = NSAlert()
            alert.messageText = title
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            let field = NSTextField(string: initial)
            field.placeholderString = "e.g. Snippets, Email templates"
            field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
    }

    /// Runs a modal dialog without the strip closing underneath it, then gives
    /// the strip its keyboard focus back.
    private func withDialog<T>(_ body: () -> T) -> T {
        keepOpen = true
        NSApp.activate(ignoringOtherApps: true)
        let result = body()
        keepOpen = false
        panel.makeKeyAndOrderFront(nil)
        return result
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            self.handle(event)
            return nil
        }
    }

    /// The strip's height depends on the text size; resize it in one step
    /// (bottom edge fixed) and re-measure an open preview.
    private func textScaleChanged() {
        guard panel.isVisible else { return }
        panel.setFrame(stripFrame(), display: true)
        layoutPreview()
    }

    // MARK: Shortcut editing (in the bar)

    /// Turns the bar's "⌃⌘Z opens" into the recorder. The global hotkey is off
    /// while recording, so pressing the current combination is recorded too
    /// instead of closing the strip.
    func startRecordingShortcut() {
        guard !model.recordingShortcut, let hooks = shortcutHooks else { return }
        setPreview(false)
        model.shortcutError = nil
        model.recordingShortcut = true
        hooks.suspend()
    }

    /// - Parameter keepNew: `true` after a new shortcut was registered; otherwise the old one comes back.
    private func stopRecordingShortcut(keepNew: Bool) {
        guard model.recordingShortcut else { return }
        model.recordingShortcut = false
        model.shortcutError = nil
        if !keepNew { shortcutHooks?.resume() }
    }

    private func recordShortcut(_ event: NSEvent) {
        let pressed = Shortcut(event: event)
        if event.keyCode == 53, pressed.carbonModifiers == 0 {  // esc
            stopRecordingShortcut(keepNew: false)
            return
        }
        guard pressed.isAllowed else {
            model.shortcutError = "\(pressed.label) needs ⌃ or ⌥"
            return
        }
        guard shortcutHooks?.apply(pressed) == true else {
            model.shortcutError = "macOS won't allow \(pressed.label)"
            return
        }
        stopRecordingShortcut(keepNew: true)
    }

    private func resetShortcut() {
        guard model.recordingShortcut, let hooks = shortcutHooks else { return }
        if hooks.apply(.default) {
            stopRecordingShortcut(keepNew: true)
        } else {
            model.shortcutError = "macOS won't allow \(Shortcut.default.label) right now"
        }
    }

    private func handle(_ event: NSEvent) {
        if model.recordingShortcut {
            recordShortcut(event)
            return
        }
        let items = model.visibleItems(in: store)
        let flags = event.modifierFlags
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        let current = model.selected < items.count ? items[model.selected] : nil

        switch event.keyCode {
        case 53:  // esc: close preview, then clear search, then close
            if model.previewing {
                setPreview(false)
            } else if !model.query.isEmpty {
                model.query = ""
                model.selected = 0
            } else {
                hide()
            }
        case 123, 126:  // left, up
            model.selected = max(0, model.selected - 1)
        case 124, 125:  // right, down
            model.selected = min(max(items.count - 1, 0), model.selected + 1)
        case 36, 76:  // return, enter; shift = plain text
            if let current { pick(current, plain: shift) }
        case 48:  // tab: next board; shift-tab: previous
            cycleBoard(by: shift ? -1 : 1)
        case 49 where model.query.isEmpty || model.previewing:  // space previews unless you're typing a search
            if current != nil { setPreview(!model.previewing) }
        case 51:  // delete
            if command {
                if let current { delete(current) }
            } else if !model.query.isEmpty {
                model.query.removeLast()
                model.selected = 0
            }
        default:
            guard let key = event.charactersIgnoringModifiers?.lowercased(), !key.isEmpty else { return }
            if command {
                switch key {
                case "=", "+": TextScale.shared.bigger()
                case "-", "_": TextScale.shared.smaller()
                case "0": TextScale.shared.reset()
                case "y": if current != nil { setPreview(!model.previewing) }
                case "c": if let current { copyOnly(current) }
                case "v":
                    if let text = NSPasteboard.general.string(forType: .string) {
                        model.query += text.components(separatedBy: .newlines).first ?? ""
                        model.selected = 0
                    }
                default:
                    if let digit = Int(key), (1...9).contains(digit), digit - 1 < items.count {
                        pick(items[digit - 1], plain: shift)
                    }
                }
                return
            }
            if flags.contains(.control) { return }
            if let typed = event.characters,
               typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                model.query += typed
                model.selected = 0
            }
        }
    }
}
