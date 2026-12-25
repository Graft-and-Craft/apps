import SwiftUI

struct PortView: View {
    @ObservedObject var model: PortModel
    let menu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelHeader(title: "Ports in use", menu: menu)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Port, app or folder, like 3000", text: $model.search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if model.dev.isEmpty, !model.isSearching {
                        Text("No servers running. Start one and it shows here.").foregroundStyle(.secondary).padding(.vertical, 6)
                    }
                    ForEach(model.dev) { row($0) }
                    if let port = model.takenByOther {
                        Text("Port \(String(port)) is in use, but by macOS or another user, so its name is hidden. In Terminal, \u{201C}sudo lsof -i :\(String(port))\u{201D} shows it.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if model.isSearching, model.matching.isEmpty {
                        Text(Int(model.search) != nil ? "Port \(model.search) is free." : "Nothing matches \u{201C}\(model.search)\u{201D}.").foregroundStyle(.secondary)
                    }
                    if !model.others.isEmpty {
                        if !model.isSearching {
                            Button { model.showsOthers.toggle() } label: {
                                Label("\(model.others.count) more from macOS and your apps", systemImage: model.showsOthers ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).padding(.top, 4)
                        }
                        if model.showsOthers || model.isSearching { ForEach(model.others) { row($0) } }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: AppShell.isDemo ? 268 : 380)
            Divider()
            HStack {
                if let address = model.localAddress {
                    Text("This Mac on your network: \(address)").foregroundStyle(.secondary).textSelection(.enabled)
                    Spacer()
                    Button(model.copied == address ? "Copied" : "Copy") { model.copy(address) }.controlSize(.small).accessibilityLabel("Copy this Mac's address")
                } else {
                    Text("This Mac isn't on a network.").foregroundStyle(.secondary)
                }
            }.font(.callout)
        }
        .padding(18)
        .frame(width: 440)
    }

    private func row(_ p: Port) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(String(p.number)).font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit()).frame(width: 50, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.name).font(.body.weight(.medium)).lineLimit(1)
                    if p.everyone { Text("on your network").font(.caption).foregroundStyle(.secondary).help("Other devices on your network can reach it at \(model.localAddress ?? "this Mac's address"):\(String(p.number))") }
                }
                Text(detail(p)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help([(p.folder as NSString?)?.abbreviatingWithTildeInPath, p.command].compactMap { $0 }.joined(separator: "\n"))
            }
            Spacer(minLength: 6)
            if p.isDev, p.opensInBrowser { button("safari", "Open \(p.address)") { if let url = URL(string: p.address) { NSWorkspace.shared.open(url) } } }
            button(model.copied == copyText(p) ? "checkmark" : "doc.on.doc", "Copy \(copyText(p))") { model.copy(copyText(p)) }
            if p.isDev, !p.isContainer {
                if model.asked.contains(p.pid) {
                    Button("Force") { if AppShell.confirm("Force \(p.name) to stop?", "It was asked to stop and hasn't. Work it hasn't saved is lost.", button: "Force Stop") { model.forceStop(p) } }
                        .controlSize(.small).accessibilityLabel("Force \(p.name) on \(String(p.number)) to stop")
                } else {
                    button("stop.circle", "Stop \(p.name) on \(String(p.number))") { model.stopProgram(p) }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    /// Reachable from the network: copy the address a phone can open.
    private func copyText(_ p: Port) -> String {
        if p.everyone, let host = model.localAddress { return "http://\(host):\(p.number)" }
        return p.address
    }

    private func detail(_ p: Port) -> String {
        if p.isContainer { return "A container. Stop it in \(p.name)." }
        let place = p.folder.map { ($0 as NSString).lastPathComponent }
        let time = p.started.map { "running for \(Ports.duration(Date().timeIntervalSince($0)))" }
        return [place, time].compactMap { $0 }.joined(separator: ", ")
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 24, height: 22).contentShape(Rectangle()) }.buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}
