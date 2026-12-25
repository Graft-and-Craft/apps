import SwiftUI
import UniformTypeIdentifiers

struct PileView: View {
    @ObservedObject var pile: Pile
    let actions: PileActions

    var body: some View {
        VStack(spacing: 0) {
            if pile.pages.isEmpty {
                DropPrompt(symbol: "square.stack.3d.up", title: "Drop pictures and PDFs here",
                           detail: "They become one PDF, or one picture, in the order you choose.", button: "Choose Files…", action: actions.choose)
            } else {
                pages
                Divider()
                bar
            }
            if let message = pile.message {
                Text(message).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onFiles { pile.add($0) }
    }

    private var pages: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 16)], spacing: 16) {
                ForEach(Array(pile.pages.enumerated()), id: \.element.id) { i, page in
                    tile(page, number: i + 1)
                        .onDrag { NSItemProvider(object: page.id.uuidString as NSString) }
                        .onDrop(of: [.text], isTargeted: nil) { providers in
                            _ = providers.first?.loadObject(ofClass: NSString.self) { text, _ in
                                guard let id = (text as? String).flatMap(UUID.init(uuidString:)) else { return }
                                DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.15)) { pile.move(id, to: page.id) } }
                            }
                            return true
                        }
                }
            }
            .padding(20)
        }
    }

    private func tile(_ page: PilePage, number: Int) -> some View {
        let chosen = pile.selected == page.id
        return VStack(spacing: 8) {
            Image(nsImage: page.thumbnail).resizable().scaledToFit()
                .rotationEffect(.degrees(Double(page.turns) * 90))
                .frame(height: 140).frame(maxWidth: .infinity)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            Text("\(number)  \(page.name)").font(.caption).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 2) {
                icon("arrow.left", "Move \(page.name) earlier") { pile.move(page.id, by: -1) }.disabled(number == 1)
                icon("arrow.right", "Move \(page.name) later") { pile.move(page.id, by: 1) }.disabled(number == pile.pages.count)
                icon("rotate.right", "Turn \(page.name)") { pile.turn(page.id) }
                icon("trash", "Remove \(page.name)") { pile.remove(page.id) }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(chosen ? 0.10 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(chosen ? 0.6 : 0), lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { pile.selected = page.id }
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 26, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }

    private var bar: some View {
        HStack(spacing: 14) {
            Button("Add…", action: actions.choose)
            Button("Clear") { pile.clear() }
            Picker("Picture page size", selection: $pile.paper) { ForEach(Paper.allCases) { Text($0.rawValue).tag($0) } }
                .fixedSize()
            Toggle("Smaller file", isOn: $pile.smaller).help("Pictures at 150 dots per inch: right for email, still fine to print")
            Spacer(minLength: 0)
            Menu("Save as Picture") {
                Button("Stacked, Top to Bottom…") { actions.savePicture(.down) }
                Button("Side by Side…") { actions.savePicture(.across) }
            }.fixedSize()
            Button("Save PDF…", action: actions.savePDF).keyboardShortcut("s").buttonStyle(.borderedProminent)
        }
        .padding(14)
    }
}

/// The parts that open panels.
@MainActor
final class PileActions: NSObject {
    let pile: Pile
    init(pile: Pile) { self.pile = pile }

    @objc func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .pdf, .folder]
        if panel.runModal() == .OK { pile.add(panel.urls) }
    }

    @objc func savePDF() {
        guard !pile.pages.isEmpty, let url = ask("Pages.pdf", [.pdf]) else { return }
        if pile.pdf().write(to: url) { shown(url) } else { failed(url) }
    }

    func savePicture(_ join: Pile.Join) {
        guard let url = ask("Pages.jpg", [.jpeg, .png]) else { return }
        if let image = pile.picture(join), Picture.write(image, to: url) { shown(url) } else { failed(url) }
    }

    private func ask(_ name: String, _ types: [UTType]) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = types
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func shown(_ url: URL) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        pile.message = "Saved \(url.lastPathComponent), \(byteText(Int64(size)))."
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func failed(_ url: URL) {
        pile.message = "Couldn't save \(url.lastPathComponent). Is there room on the disk, and can you write to that folder?"
    }
}
