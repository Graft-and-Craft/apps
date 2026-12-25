import SwiftUI

struct BusyView: View {
    @ObservedObject var model: BusyModel
    let menu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelHeader(title: "What's busy", detail: [model.heat, model.summary].compactMap { $0 }.joined(separator: " "), menu: menu)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Look up a name, like rapportd", text: $model.search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.shown) { row($0) }
                    ForEach(model.notRunning, id: \.self) { name in
                        card(name, isOpen: model.open == name) {
                            VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.medium); Text("Not running now").font(.caption).foregroundStyle(.secondary) }
                        } details: { explain(Explanations.of(name)) }
                    }
                    if !model.search.isEmpty, model.shown.isEmpty, model.notRunning.isEmpty {
                        Text("Nothing called \u{201C}\(model.search)\u{201D} is running, and WhatsBusy doesn't know it.").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: AppShell.isDemo ? 408 : 420)
        }
        .padding(18)
        .frame(width: 440)
    }

    private func card<Top: View, Details: View>(_ id: String, isOpen: Bool, @ViewBuilder top: () -> Top, @ViewBuilder details: () -> Details) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { model.open = isOpen ? nil : id } label: {
                HStack { top(); Spacer(minLength: 8); Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.caption).foregroundStyle(.secondary) }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if isOpen { details() }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    private func row(_ item: BusyItem) -> some View {
        card(item.id, isOpen: model.open == item.id) {
            HStack(spacing: 10) {
                Image(nsImage: Processes.icon(item.bundle)).resizable().frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                    Text(Busy.plain(item)).font(.caption).foregroundStyle(.secondary).lineLimit(model.open == item.id ? 3 : 1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(Int(item.percent.rounded()))%").monospacedDigit()
                    // The busiest fills the bar (or one whole core, when nothing works that hard).
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(Color.primary.opacity(0.75)).frame(width: max(3, 64 * min(1, item.percent / max(100, model.items.first?.percent ?? 0))))
                    }.frame(width: 64, height: 4)
                }.help("100% is one processor core. This Mac has \(model.cores).")
            }
        } details: {
            if let e = item.programs.lazy.compactMap(Explanations.of).first, item.isSystem {
                explain(e)
            } else {
                line("Working on it", item.programs.prefix(4).joined(separator: ", ") + (item.programs.count > 4 ? " and \(item.programs.count - 4) more" : ""))
                line("What helps", item.isSystem ? "Restart the Mac if it stays busy for hours." : item.bundle != nil ? "Close its windows or tabs, or quit it. Reopen it if you need it." : "Stop it where you started it, or quit it here.")
            }
            HStack {
                Text("Uses \(byteText(item.memory)) of memory").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if item.isMine, !item.isSystem {
                    if model.asked.contains(item.id) {
                        Button("Force Quit") { if AppShell.confirm("Force \(item.name) to quit?", "It was asked to quit and hasn't. Anything not saved is lost.", button: "Force Quit") { model.forceQuit(item) } }.accessibilityLabel("Force \(item.name) to quit")
                    } else {
                        Button("Quit") { model.quit(item) }.accessibilityLabel("Quit \(item.name)")
                    }
                }
            }
        }
    }

    @ViewBuilder private func explain(_ e: Explanation?) -> some View {
        if let e { line("Why it gets busy", e.busy); line("What helps", e.help) }
    }

    private func line(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.semibold))
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
