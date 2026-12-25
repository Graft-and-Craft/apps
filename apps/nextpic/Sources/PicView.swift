import SwiftUI

/// The picture, drawn by AppKit so zooming stays sharp and pinching and dragging work.
struct Canvas: NSViewRepresentable {
    @ObservedObject var roll: Roll

    func makeNSView(context: Context) -> CanvasView { CanvasView(roll: roll) }
    func updateNSView(_ view: CanvasView, context: Context) { view.update() }

    final class CanvasView: NSView {
        private let roll: Roll
        private let picture = CALayer()
        private let player = NSImageView()
        private var shown: URL?
        private var offset = CGPoint.zero

        init(roll: Roll) {
            self.roll = roll
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            picture.contentsGravity = .resize
            picture.minificationFilter = .trilinear
            layer?.addSublayer(picture)
            player.animates = true
            player.imageScaling = .scaleProportionallyUpOrDown
            player.isHidden = true
            addSubview(player)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var mouseDownCanMoveWindow: Bool { false }
        override func layout() { super.layout(); update() }

        /// Where the picture goes: whole, never larger than its own pixels until zoomed.
        static func fit(_ size: CGSize, in box: CGSize, scale: CGFloat, zoom: CGFloat) -> CGSize {
            guard size.width > 0, size.height > 0 else { return .zero }
            let k = min(box.width / size.width, box.height / size.height, 1 / scale)
            return CGSize(width: size.width * k * zoom, height: size.height * k * zoom)
        }

        func update() {
            if shown != roll.current { offset = .zero; shown = roll.current }
            if roll.zoom == 1 { offset = .zero }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            player.isHidden = roll.moving == nil
            picture.isHidden = roll.moving != nil || roll.image == nil
            if let moving = roll.moving { if player.image !== moving { player.image = moving }; player.frame = bounds; return }
            player.image = nil
            guard let image = roll.image else { picture.contents = nil; return }
            let turned = roll.turns % 2 != 0
            let size = CGSize(width: image.width, height: image.height), box = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
            // The full picture replaces a smaller one while zoomed; keep the same place on screen.
            let f = Self.fit(size, in: box, scale: window?.backingScaleFactor ?? 2, zoom: roll.zoom), on = turned ? CGSize(width: f.height, height: f.width) : f
            let room = CGSize(width: max(0, (on.width - bounds.width) / 2), height: max(0, (on.height - bounds.height) / 2))
            offset = CGPoint(x: min(room.width, max(-room.width, offset.x)), y: min(room.height, max(-room.height, offset.y)))
            picture.contents = image
            picture.magnificationFilter = roll.zoom > 8 ? .nearest : .linear
            picture.setAffineTransform(.identity)
            picture.bounds = CGRect(origin: .zero, size: f)
            picture.position = CGPoint(x: bounds.midX + offset.x, y: bounds.midY + offset.y)
            picture.setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(roll.turns) * .pi / 2))
        }

        override func magnify(with event: NSEvent) { roll.zoom(by: 1 + event.magnification); update() }
        override func scrollWheel(with event: NSEvent) {
            if event.modifierFlags.contains(.command) { roll.zoom(by: 1 + event.scrollingDeltaY / 100); return update() }
            guard roll.zoom > 1 else { return }
            offset.x += event.scrollingDeltaX; offset.y -= event.scrollingDeltaY
            update()
        }
        override func mouseDragged(with event: NSEvent) {
            guard roll.zoom > 1 else { return }
            offset.x += event.deltaX; offset.y -= event.deltaY
            update()
        }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { roll.zoom > 1 ? (roll.zoom = 1) : roll.zoom(by: 3); update() }
        }
    }
}

struct PicView: View {
    @ObservedObject var roll: Roll
    let choose: () -> Void
    let makeDefault: () -> Void

    var body: some View {
        if roll.pictures.isEmpty, roll.problem == nil {
            VStack(spacing: 14) {
                DropPrompt(symbol: "photo.on.rectangle.angled", title: "Drop a picture or a folder here", detail: "Then use the arrow keys to go through the whole folder.", button: "Choose…", action: choose)
                Button("Open Pictures with NextPic from Finder…", action: makeDefault).buttonStyle(.link).padding(.bottom, 24)
            }.onFiles { roll.open($0) }
        } else {
            VStack(spacing: 0) {
                ZStack {
                    Canvas(roll: roll).accessibilityLabel(roll.current?.lastPathComponent ?? "Picture")
                    if let problem = roll.problem {
                        Text(problem).multilineTextAlignment(.center).padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)).padding(30)
                            .frame(maxHeight: .infinity, alignment: roll.image == nil ? .center : .bottom)
                    }
                }
                bar
            }
            .onFiles { roll.open($0) }
        }
    }

    private var bar: some View {
        HStack(spacing: 4) {
            icon("arrow.left", "Previous picture") { roll.step(-1) }.disabled(roll.pictures.count < 2)
            icon("arrow.right", "Next picture") { roll.step(1) }.disabled(roll.pictures.count < 2)
            Text(roll.position).monospacedDigit().padding(.leading, 6)
            Text(roll.details).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 10)
            Spacer(minLength: 12)
            Picker("Order", selection: $roll.order) { ForEach(Roll.Order.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize().accessibilityLabel("Order")
            icon("minus.magnifyingglass", "Zoom out") { roll.zoom(by: 1 / 1.5) }.disabled(roll.zoom <= 1)
            icon("plus.magnifyingglass", "Zoom in") { roll.zoom(by: 1.5) }
            icon("rotate.right", "Turn on screen") { roll.turns = (roll.turns + 1) % 4 }
            if let last = roll.trashed.last { Button("Put Back") { roll.putBack() }.help("Take \(last.from.lastPathComponent) out of the Trash") }
            icon("trash", "Move to Trash") { roll.trash() }.disabled(roll.current == nil)
        }.padding(.horizontal, 12).frame(height: 44).background(.bar)
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}
