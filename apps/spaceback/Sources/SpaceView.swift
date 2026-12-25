import SwiftUI

struct SpaceView: View {
    @ObservedObject var model: SpaceModel
    let chooseFolder: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if let d = model.disk {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(byteText(d.free + d.clearable)) free").font(.title2.weight(.semibold))
                        Text("of \(byteText(d.size))").foregroundStyle(.secondary)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.1))
                            Capsule().fill(Color.primary.opacity(0.8)).frame(width: max(4, g.size.width * CGFloat(d.size - d.free - d.clearable) / CGFloat(max(1, d.size))))
                        }
                    }.frame(height: 8).accessibilityHidden(true)
                }
                if let note = model.note {
                    HStack(alignment: .firstTextBaseline) { Text(note).fixedSize(horizontal: false, vertical: true); Spacer(); Button("Open Trash") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) } }
                }
                Picker("Show", selection: $model.page) { ForEach(SpaceModel.Page.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 14)
            if model.page == .safe { safe } else { folders }
        }
    }

    // MARK: Safe to clear

    @ViewBuilder private var safe: some View {
        ScrollView {
            VStack(spacing: 10) {
                if model.kinds.isEmpty {
                    if model.isLooking { ProgressView("Measuring…").padding(40) } else { Text("Nothing to clear.").foregroundStyle(.secondary).padding(40) }
                }
                ForEach(model.kinds) { kind($0) }
                if !model.looksInDownloads, !model.isLooking, !AppShell.isDemo {
                    HStack {
                        Text("Old installers can be in Downloads. macOS asks before SpaceBack may look there.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 12)
                        Button("Look in Downloads") { model.lookInDownloads() }
                    }.padding(.horizontal, 14).padding(.vertical, 6)
                }
            }.padding(.horizontal, 20).padding(.bottom, 16)
        }
        Divider()
        HStack {
            Text(model.chosenItems.isEmpty ? "Nothing chosen" : "\(byteText(model.chosenBytes)) chosen").foregroundStyle(.secondary)
            Spacer()
            Button("Measure Again") { model.scan() }.disabled(model.isLooking)
            Button("Move to Trash") { model.clear() }.buttonStyle(.borderedProminent).disabled(model.chosenItems.isEmpty || model.isLooking)
        }.padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func kind(_ k: Kind) -> some View {
        let isOpen = model.open.contains(k.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Toggle(k.title, isOn: Binding(get: { model.isOn(k) }, set: { _ in model.toggle(k) })).labelsHidden().toggleStyle(.checkbox).disabled(k.items.allSatisfy(\.isInUse))
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.title).fontWeight(.semibold)
                    Text(k.after).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(byteText(k.bytes)).monospacedDigit().fontWeight(.semibold)
            }
            Button { if isOpen { model.open.remove(k.id) } else { model.open.insert(k.id) } } label: {
                Label("\(k.items.count) item\(k.items.count == 1 ? "" : "s")", systemImage: isOpen ? "chevron.down" : "chevron.right").font(.callout).foregroundStyle(.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.leading, 26).accessibilityLabel("\(isOpen ? "Hide" : "Show") items in \(k.title)")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(k.items) { i in
                        HStack(spacing: 10) {
                            Toggle(i.name, isOn: Binding(get: { model.chosen.contains(i.id) && !i.isInUse }, set: { _ in model.toggle(i) })).labelsHidden().toggleStyle(.checkbox).disabled(i.isInUse)
                            Text(i.name).lineLimit(1).truncationMode(.middle)
                            if i.isInUse { Text("open now").font(.caption).foregroundStyle(.secondary).help("Quit it first, then measure again") }
                            Spacer(minLength: 8)
                            Text(byteText(i.bytes)).monospacedDigit().foregroundStyle(.secondary)
                            finder(i)
                        }.padding(.vertical, 4)
                    }
                }.padding(.leading, 26)
            }
        }.padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }

    private func finder(_ i: Leftover) -> some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([i.url]) } label: { Image(systemName: "magnifyingglass").frame(width: 22, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help("Show in Finder").accessibilityLabel("Show \(i.name) in Finder")
    }

    // MARK: Folders

    @ViewBuilder private var folders: some View {
        HStack(spacing: 4) {
            ForEach(Array(model.trail.enumerated()), id: \.element.path) { i, url in
                if i > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                Button(url.path == model.home.path ? "Home" : url.path == "/" ? "Mac" : url.lastPathComponent) { model.look(url) }.buttonStyle(.borderless).lineLimit(1)
            }
            Spacer()
            Button("Choose Folder…", action: chooseFolder)
        }.padding(.horizontal, 20).padding(.bottom, 10)
        Divider()
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.isMeasuring { ProgressView("Measuring… A large folder can take a minute.").padding(40) }
                let top = max(1, model.items.first?.bytes ?? 1)
                ForEach(model.items) { i in
                    let isFolder = i.url.hasDirectoryPath && !NSWorkspace.shared.isFilePackage(atPath: i.url.path)
                    HStack(spacing: 10) {
                        Button { if isFolder { model.look(i.url) } } label: {
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: i.url.path)).resizable().frame(width: 22, height: 22)
                                Text(i.name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 8)
                                ZStack(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.08)); Capsule().fill(Color.primary.opacity(0.7)).frame(width: max(2, 120 * CGFloat(i.bytes) / CGFloat(top))) }.frame(width: 120, height: 5)
                                Text(byteText(i.bytes)).monospacedDigit().frame(width: 80, alignment: .trailing)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).opacity(isFolder ? 1 : 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("\(i.name), \(byteText(i.bytes))")
                        finder(i)
                    }.padding(.horizontal, 20).padding(.vertical, 6)
                }
                if !model.isMeasuring, model.items.isEmpty { Text("This folder is empty, or macOS doesn't let SpaceBack see it.").foregroundStyle(.secondary).padding(40) }
            }.padding(.vertical, 6)
        }
        if model.closed > 0 {
            Divider()
            Text("macOS keeps \(model.closed.formatted()) folder\(model.closed == 1 ? "" : "s") here closed to apps, so \(model.closed == 1 ? "it isn't" : "they aren't") counted.").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10)
        }
    }
}
