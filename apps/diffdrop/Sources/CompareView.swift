import SwiftUI

struct CompareView: View {
    @ObservedObject var model: CompareModel
    /// Asks for a file or folder; true for the left side.
    let choose: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                side(model.left, true)
                Button { model.swap() } label: { Image(systemName: "arrow.left.arrow.right") }.buttonStyle(.borderless).disabled(model.left == nil || model.right == nil).help("Swap sides").accessibilityLabel("Swap sides")
                side(model.right, false)
            }.padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            if model.left == nil || model.right == nil {
                DropPrompt(symbol: "square.split.2x1", title: "Drop two files or two folders here", detail: "Text, code, PDF, Word, pictures or any other file. Nothing leaves your Mac.", button: "Choose…") { choose(model.left == nil) }
            } else {
                HStack(spacing: 0) {
                    if let folder = model.folder { list(folder).frame(width: 240); Divider() }
                    VStack(spacing: 0) { content.frame(maxWidth: .infinity, maxHeight: .infinity); Divider(); footer }
                }
            }
        }
        .onFiles { model.drop($0) }
    }

    private func side(_ url: URL?, _ left: Bool) -> some View {
        Button { choose(left) } label: {
            HStack(spacing: 8) {
                if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18) } else { Image(systemName: "plus") }
                Text(url?.lastPathComponent ?? (left ? "Choose the first" : "Choose the second")).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: 30).background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(url?.path ?? "").accessibilityLabel(url.map { "\(left ? "Left" : "Right"): \($0.lastPathComponent)" } ?? (left ? "Choose the first" : "Choose the second"))
        .onFiles { urls in if urls.count > 1 { model.drop(urls) } else if let u = urls.first { model.set(u, onLeft: left) } }
    }

    private func list(_ items: [FolderDiff.Item]) -> some View {
        let changed = items.filter { $0.state != .same }, same = items.filter { $0.state == .same }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                Text(changed.isEmpty ? "No differences" : "\(changed.count) of \(items.count) files differ").font(.callout).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 4)
                ForEach(changed) { item($0) }
                if !same.isEmpty {
                    Button { model.showsSame.toggle() } label: { Label("\(same.count) the same", systemImage: model.showsSame ? "chevron.down" : "chevron.right").foregroundStyle(.secondary) }.buttonStyle(.plain).padding(8)
                    if model.showsSame { ForEach(same) { item($0) } }
                }
            }.padding(8)
        }
    }

    private func item(_ i: FolderDiff.Item) -> some View {
        Button { model.open(i) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text((i.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text([i.state.rawValue, (i.path as NSString).deletingLastPathComponent].filter { !$0.isEmpty }.joined(separator: ", in ")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(model.file == i.path ? 0.1 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain).help(i.path).accessibilityLabel("\(i.path), \(i.state.rawValue)")
    }

    @ViewBuilder private var content: some View {
        switch model.result {
        case let .text(t)?: lines(t)
        case let .pictures(l, r)?:
            HStack(spacing: 1) { picture(l); picture(r) }.padding(16)
        case let .other(l, r)?:
            message(model.same ? "These files are identical, byte for byte." : "These files differ. They aren't text or pictures, so DiffDrop can't show where.", "\(byteText(l)) on the left, \(byteText(r)) on the right")
        case let .failed(why)?: message(why, "")
        case nil: if model.isWorking { ProgressView() } else { message(model.summary, "") }
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) { Text(title).multilineTextAlignment(.center); Text(detail).foregroundStyle(.secondary) }.padding(30)
    }

    private func picture(_ image: NSImage) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
            let rep = image.representations.first
            Text("\(rep?.pixelsWide ?? 0) × \(rep?.pixelsHigh ?? 0)").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func lines(_ t: CompareModel.TextResult) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.visible, id: \.id) { v in
                        if let row = v.row { line(row, t) } else {
                            Button { model.onlyChanges = false } label: { Text("\(v.hidden) unchanged line\(v.hidden == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 5).background(Color.primary.opacity(0.04)).contentShape(Rectangle()) }.buttonStyle(.plain).help("Show all lines")
                        }
                    }
                }.padding(.vertical, 6)
            }
            .onChange(of: model.at) { if model.changes.indices.contains(model.at) { withAnimation(.easeOut(duration: 0.15)) { reader.scrollTo(model.changes[model.at], anchor: .center) } } }
        }
    }

    private func line(_ row: Diff.Row, _ t: CompareModel.TextResult) -> some View {
        var marks: (left: [Range<Int>], right: [Range<Int>]) = ([], [])
        if case let .changed(l, r) = row { marks = Diff.marks(t.left[l], t.right[r]) }
        return HStack(alignment: .top, spacing: 0) {
            half(row.left, row.left.map { t.left[$0] }, marks.left, row.isSame ? nil : .red)
            Divider()
            half(row.right, row.right.map { t.right[$0] }, marks.right, row.isSame ? nil : .green)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func half(_ number: Int?, _ text: String?, _ marks: [Range<Int>], _ tint: Color?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number.map { String($0 + 1) } ?? "").foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
            // The sign says it without color.
            Text(tint == nil || text == nil ? " " : tint == .red ? "−" : "+")
            Text(marked(text ?? "", marks, tint)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, design: .monospaced)).padding(.vertical, 1.5).padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(text == nil ? Color.primary.opacity(0.03) : tint?.opacity(0.12) ?? .clear)
    }

    private func marked(_ text: String, _ marks: [Range<Int>], _ tint: Color?) -> AttributedString {
        // A line of a packed file can be megabytes long; showing it whole would stall.
        let shown = text.count > 4_000 ? String(text.prefix(4_000)) + "…" : text
        var out = AttributedString(shown.isEmpty ? " " : shown)
        for m in marks where m.upperBound <= shown.count {
            let a = out.index(out.startIndex, offsetByCharacters: m.lowerBound), b = out.index(out.startIndex, offsetByCharacters: m.upperBound)
            out[a..<b].backgroundColor = tint?.opacity(0.35)
        }
        return out
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text(model.summary).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if case .text? = model.result {
                Toggle("Only changes", isOn: $model.onlyChanges)
                Toggle("Ignore spaces", isOn: $model.ignoreSpaces)
                Button("Copy Patch") { model.copyPatch() }.disabled(model.changes.isEmpty).help("The changes in the form git apply and patch read")
                ControlGroup {
                    Button { model.step(-1) } label: { Image(systemName: "chevron.up") }.accessibilityLabel("Previous change").help("Previous change (Command-Up)").keyboardShortcut(.upArrow, modifiers: .command)
                    Button { model.step(1) } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Next change").help("Next change (Command-Down)").keyboardShortcut(.downArrow, modifiers: .command)
                }.frame(width: 64).disabled(model.changes.count < 2)
            }
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
}
